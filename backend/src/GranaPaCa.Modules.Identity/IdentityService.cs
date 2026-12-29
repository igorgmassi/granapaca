using System.Net.Mail;
using System.Security.Cryptography;
using System.Text;
using Dapper;
using GranaPaCa.Modules.Identity.Contracts;
using GranaPaCa.Modules.Keyring.Contracts;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.Configuration;
using Npgsql;

namespace GranaPaCa.Modules.Identity;

internal sealed class IdentityService(
    NpgsqlDataSource dataSource,
    IEnvelopeEncryptor envelopeEncryptor,
    IKeyedHashService keyedHashService,
    SessionService sessionService,
    IConfiguration configuration) : IIdentityPurgeService, IHouseholdDirectory
{
    private const string AppName = "GranaPaCa";
    private const string AppVersion = "0.2.0";
    private const int CurrentApiVersion = 1;
    private const string DefaultTimezone = "America/Sao_Paulo";
    private const string DefaultDeviceName = "Dispositivo desconhecido";
    private const string TotpPurpose = "identity.totp";
    private const string RecoveryCodeHashPurpose = "identity.recovery_code";
    private const string OwnerTable = "identity.owner";
    private const string TotpSecretColumn = "totp_secret_enc";
    private const long SetupAdvisoryLockKey = 7284910321L;
    private const int MaxFailedAttemptsPerEmailWindow = 5;
    private const int MaxFailedAttemptsPerIpWindow = 10;
    private const int RecoveryCodeCount = 8;

    private static readonly TimeSpan PendingTotpLifetime = TimeSpan.FromMinutes(15);
    private static readonly long CleanupIntervalTicks = TimeSpan.FromMinutes(15).Ticks;

    private static readonly ErrorResponse InvalidCredentialsError = new(
        "invalid_credentials",
        "E-mail, senha ou código inválidos.");

    private static readonly ErrorResponse RateLimitedError = new(
        "rate_limited",
        "Muitas tentativas de acesso. Tente novamente em alguns minutos.");

    private long _lastCleanupUtcTicks;

    internal async Task<ServerInfoResponse> GetServerInfoAsync(CancellationToken cancellationToken)
    {
        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var ownerConfigured = await connection.ExecuteScalarAsync<bool>(new CommandDefinition(
            "SELECT EXISTS (SELECT 1 FROM identity.owner)",
            cancellationToken: cancellationToken));

        return new ServerInfoResponse(
            AppName,
            AppVersion,
            CurrentApiVersion,
            ownerConfigured,
            ResolveProviderMode());
    }

    internal async Task<IResult> SetupOwnerAsync(
        SetupRequest? request,
        CancellationToken cancellationToken)
    {
        if (request is null)
        {
            return Results.BadRequest(new ErrorResponse("invalid_request", "Corpo da requisição inválido."));
        }

        var email = NormalizeEmail(request.Email);
        if (!IsValidEmail(email))
        {
            return Results.BadRequest(new ErrorResponse("invalid_email", "Informe um endereço de e-mail válido."));
        }

        var displayName = request.DisplayName?.Trim();
        if (string.IsNullOrEmpty(displayName) || displayName.Length > 120)
        {
            return Results.BadRequest(new ErrorResponse("invalid_display_name", "Informe um nome de exibição válido."));
        }

        var (isStrong, passwordReason) = PasswordPolicy.Validate(request.Password);
        if (!isStrong)
        {
            return Results.BadRequest(new ErrorResponse("weak_password", passwordReason!));
        }

        var householdName = string.IsNullOrWhiteSpace(request.HouseholdName)
            ? $"Casa de {displayName}"
            : request.HouseholdName.Trim();
        if (householdName.Length > 120)
        {
            householdName = householdName[..120];
        }

        var timezone = string.IsNullOrWhiteSpace(request.Timezone)
            ? DefaultTimezone
            : request.Timezone.Trim();
        if (!TimeZoneInfo.TryFindSystemTimeZoneById(timezone, out _))
        {
            return Results.BadRequest(new ErrorResponse("invalid_timezone", "Fuso horário inválido."));
        }

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);

        var alreadyConfigured = await connection.ExecuteScalarAsync<bool>(new CommandDefinition(
            "SELECT EXISTS (SELECT 1 FROM identity.owner)",
            cancellationToken: cancellationToken));
        if (alreadyConfigured)
        {
            return Results.Conflict(new ErrorResponse(
                "owner_already_configured",
                "Esta instância já possui um proprietário configurado."));
        }

        var passwordHash = PasswordHasher.Hash(request.Password!);

        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

        await connection.ExecuteAsync(new CommandDefinition(
            "SELECT pg_advisory_xact_lock(@LockKey)",
            new { LockKey = SetupAdvisoryLockKey },
            transaction: transaction,
            cancellationToken: cancellationToken));

        alreadyConfigured = await connection.ExecuteScalarAsync<bool>(new CommandDefinition(
            "SELECT EXISTS (SELECT 1 FROM identity.owner)",
            transaction: transaction,
            cancellationToken: cancellationToken));
        if (alreadyConfigured)
        {
            return Results.Conflict(new ErrorResponse(
                "owner_already_configured",
                "Esta instância já possui um proprietário configurado."));
        }

        var householdId = Guid.CreateVersion7();
        var ownerId = Guid.CreateVersion7();

        await connection.ExecuteAsync(new CommandDefinition(
            """
            INSERT INTO identity.household (id, name, timezone)
            VALUES (@Id, @Name, @Timezone)
            """,
            new { Id = householdId, Name = householdName, Timezone = timezone },
            transaction: transaction,
            cancellationToken: cancellationToken));

        await connection.ExecuteAsync(new CommandDefinition(
            """
            INSERT INTO identity.owner (id, household_id, email, display_name, password_hash, totp_enabled)
            VALUES (@Id, @HouseholdId, @Email, @DisplayName, @PasswordHash, false)
            """,
            new
            {
                Id = ownerId,
                HouseholdId = householdId,
                Email = email,
                DisplayName = displayName,
                PasswordHash = passwordHash,
            },
            transaction: transaction,
            cancellationToken: cancellationToken));

        await transaction.CommitAsync(cancellationToken);

        return Results.Created(
            "/api/v1/server-info",
            new SetupResponse(ownerId, householdId, email, displayName));
    }

    internal async Task<IResult> LoginAsync(
        LoginRequest? request,
        string clientIp,
        CancellationToken cancellationToken)
    {
        var email = NormalizeEmail(request?.Email);
        var normalizedIp = NormalizeClientIp(clientIp);
        var ipKey = BuildIpRateLimitKey(normalizedIp);
        var emailKey = BuildEmailRateLimitKey(email);

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        await MaybeCleanupExpiredRecordsAsync(connection, cancellationToken);

        if (await IsRateLimitedAsync(connection, ipKey, emailKey, cancellationToken))
        {
            return TooManyRequestsResult();
        }

        if (request is null || string.IsNullOrEmpty(email) || string.IsNullOrEmpty(request.Password))
        {
            PasswordHasher.VerifyDummy(request?.Password);
            await RecordAuthAttemptAsync(connection, transaction: null, ipKey, emailKey, succeeded: false, cancellationToken);
            return UnauthorizedCredentialsResult();
        }

        // Enforce password length ceiling before Argon2id hashing to prevent unauthenticated CPU/RAM DoS.
        if (request.Password.Length > PasswordHasher.MaxPasswordLength)
        {
            await RecordAuthAttemptAsync(connection, transaction: null, ipKey, emailKey, succeeded: false, cancellationToken);
            return UnauthorizedCredentialsResult();
        }

        var owner = await connection.QuerySingleOrDefaultAsync<OwnerRow>(new CommandDefinition(
            """
            SELECT id AS Id,
                   household_id AS HouseholdId,
                   email AS Email,
                   display_name AS DisplayName,
                   password_hash AS PasswordHash,
                   totp_secret_enc AS TotpSecretEnc,
                   totp_enabled AS TotpEnabled
            FROM identity.owner
            WHERE email = @Email
            """,
            new { Email = email },
            cancellationToken: cancellationToken));

        if (owner is null)
        {
            PasswordHasher.VerifyDummy(request.Password);
            await RecordAuthAttemptAsync(connection, transaction: null, ipKey, emailKey, succeeded: false, cancellationToken);
            return UnauthorizedCredentialsResult();
        }

        if (!PasswordHasher.Verify(request.Password, owner.PasswordHash))
        {
            await RecordAuthAttemptAsync(connection, transaction: null, ipKey, emailKey, succeeded: false, cancellationToken);
            return UnauthorizedCredentialsResult();
        }

        var deviceName = NormalizeDeviceName(request.DeviceName);

        if (!owner.TotpEnabled)
        {
            var pendingToken = TokenCrypto.GenerateOpaqueToken();
            var pendingId = Guid.CreateVersion7();
            var expiresAt = DateTime.UtcNow.Add(PendingTotpLifetime);

            await connection.ExecuteAsync(new CommandDefinition(
                """
                INSERT INTO identity.pending_totp_session (id, owner_id, token_hash, device_name, expires_at)
                VALUES (@Id, @OwnerId, @TokenHash, @DeviceName, @ExpiresAt)
                """,
                new
                {
                    Id = pendingId,
                    OwnerId = owner.Id,
                    TokenHash = TokenCrypto.HashToken(pendingToken),
                    DeviceName = deviceName,
                    ExpiresAt = expiresAt,
                },
                cancellationToken: cancellationToken));

            await RecordAuthAttemptAsync(connection, transaction: null, ipKey, emailKey, succeeded: true, cancellationToken);

            return Results.Ok(new PendingTotpLoginResponse("totp_setup_required", pendingToken));
        }

        var secondFactorValid = await VerifySecondFactorAsync(
            connection,
            owner,
            request.TotpCode,
            request.RecoveryCode,
            cancellationToken);

        if (!secondFactorValid)
        {
            await RecordAuthAttemptAsync(connection, transaction: null, ipKey, emailKey, succeeded: false, cancellationToken);
            return UnauthorizedCredentialsResult();
        }

        var ownerSummary = new OwnerSummary(owner.Id, owner.HouseholdId, owner.Email, owner.DisplayName);
        var issued = await sessionService.CreateSessionAsync(
            connection,
            transaction: null,
            ownerSummary,
            deviceName,
            cancellationToken);

        await RecordAuthAttemptAsync(connection, transaction: null, ipKey, emailKey, succeeded: true, cancellationToken);

        return Results.Ok(new AuthenticatedLoginResponse(
            "authenticated",
            issued.AccessToken,
            issued.RefreshToken,
            issued.ExpiresAt,
            issued.SessionId,
            issued.Owner));
    }

    internal async Task<IResult> BeginTotpSetupAsync(
        TotpSetupRequest? request,
        CancellationToken cancellationToken)
    {
        if (request is null || string.IsNullOrWhiteSpace(request.PendingToken))
        {
            return UnauthorizedCredentialsResult();
        }

        var tokenHash = TokenCrypto.HashToken(request.PendingToken);

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var pending = await QueryPendingSessionAsync(connection, tokenHash, transaction: null, lockOwner: false, cancellationToken);
        if (pending is null || pending.TotpEnabled)
        {
            return UnauthorizedCredentialsResult();
        }

        var secret = TotpService.GenerateSecret();
        try
        {
            var manualKey = TotpService.EncodeBase32(secret);
            var otpauthUri = TotpService.BuildOtpAuthUri(pending.Email, manualKey);
            var encryptedSecret = await envelopeEncryptor.EncryptAsync(
                pending.HouseholdId,
                TotpPurpose,
                secret,
                OwnerTable,
                TotpSecretColumn,
                pending.OwnerId,
                cancellationToken);

            var updated = await connection.ExecuteAsync(new CommandDefinition(
                """
                UPDATE identity.owner
                SET totp_secret_enc = @EncryptedSecret
                WHERE id = @OwnerId
                  AND totp_enabled = false
                """,
                new { OwnerId = pending.OwnerId, EncryptedSecret = encryptedSecret },
                cancellationToken: cancellationToken));

            if (updated == 0)
            {
                return UnauthorizedCredentialsResult();
            }

            return Results.Ok(new TotpSetupResponse(manualKey, otpauthUri));
        }
        finally
        {
            CryptographicOperations.ZeroMemory(secret);
        }
    }

    internal async Task<IResult> ConfirmTotpAsync(
        TotpConfirmRequest? request,
        string clientIp,
        CancellationToken cancellationToken)
    {
        if (request is null ||
            string.IsNullOrWhiteSpace(request.PendingToken) ||
            string.IsNullOrWhiteSpace(request.TotpCode))
        {
            return UnauthorizedCredentialsResult();
        }

        var tokenHash = TokenCrypto.HashToken(request.PendingToken);
        var normalizedIp = NormalizeClientIp(clientIp);
        var ipKey = BuildIpRateLimitKey(normalizedIp);

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var initialPending = await QueryPendingSessionAsync(connection, tokenHash, transaction: null, lockOwner: false, cancellationToken);
        if (initialPending is null || initialPending.TotpEnabled)
        {
            return UnauthorizedCredentialsResult();
        }

        var emailKey = BuildEmailRateLimitKey(initialPending.Email);
        if (await IsRateLimitedAsync(connection, ipKey, emailKey, cancellationToken))
        {
            return TooManyRequestsResult();
        }

        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

        // Lock identity.owner inside the transaction before reading totp_secret_enc to prevent TOCTOU with BeginTotpSetupAsync.
        var pending = await QueryPendingSessionAsync(connection, tokenHash, transaction, lockOwner: true, cancellationToken);
        if (pending is null || pending.TotpEnabled || pending.TotpSecretEnc is null)
        {
            await transaction.RollbackAsync(cancellationToken);
            return UnauthorizedCredentialsResult();
        }

        bool validCode;
        long matchedStep;
        var decryptedSecret = await envelopeEncryptor.DecryptAsync(
            pending.HouseholdId,
            pending.TotpSecretEnc,
            OwnerTable,
            TotpSecretColumn,
            pending.OwnerId,
            cancellationToken);
        try
        {
            validCode = TotpService.VerifyCode(decryptedSecret, request.TotpCode, out matchedStep);
        }
        finally
        {
            CryptographicOperations.ZeroMemory(decryptedSecret);
        }

        if (!validCode)
        {
            await transaction.RollbackAsync(cancellationToken);
            await RecordAuthAttemptAsync(connection, transaction: null, ipKey, emailKey, succeeded: false, cancellationToken);
            return UnauthorizedCredentialsResult();
        }

        var enabled = await connection.ExecuteAsync(new CommandDefinition(
            """
            UPDATE identity.owner
            SET totp_enabled = true,
                last_totp_step = @MatchedStep
            WHERE id = @OwnerId
              AND totp_enabled = false
              AND (last_totp_step IS NULL OR last_totp_step < @MatchedStep)
            """,
            new { OwnerId = pending.OwnerId, MatchedStep = matchedStep },
            transaction: transaction,
            cancellationToken: cancellationToken));

        if (enabled == 0)
        {
            await transaction.RollbackAsync(cancellationToken);
            await RecordAuthAttemptAsync(connection, transaction: null, ipKey, emailKey, succeeded: false, cancellationToken);
            return UnauthorizedCredentialsResult();
        }

        var recoveryCodes = TokenCrypto.GenerateRecoveryCodes(RecoveryCodeCount);

        await connection.ExecuteAsync(new CommandDefinition(
            "DELETE FROM identity.recovery_code WHERE owner_id = @OwnerId",
            new { OwnerId = pending.OwnerId },
            transaction: transaction,
            cancellationToken: cancellationToken));

        foreach (var code in recoveryCodes)
        {
            await connection.ExecuteAsync(new CommandDefinition(
                """
                INSERT INTO identity.recovery_code (id, owner_id, code_hash)
                VALUES (@Id, @OwnerId, @CodeHash)
                """,
                new
                {
                    Id = Guid.CreateVersion7(),
                    OwnerId = pending.OwnerId,
                    CodeHash = HashRecoveryCodeKeyed(code),
                },
                transaction: transaction,
                cancellationToken: cancellationToken));
        }

        await connection.ExecuteAsync(new CommandDefinition(
            "DELETE FROM identity.pending_totp_session WHERE owner_id = @OwnerId",
            new { OwnerId = pending.OwnerId },
            transaction: transaction,
            cancellationToken: cancellationToken));

        var ownerSummary = new OwnerSummary(pending.OwnerId, pending.HouseholdId, pending.Email, pending.DisplayName);
        var issued = await sessionService.CreateSessionAsync(
            connection,
            transaction,
            ownerSummary,
            pending.DeviceName,
            cancellationToken);

        await RecordAuthAttemptAsync(connection, transaction, ipKey, emailKey, succeeded: true, cancellationToken);

        await transaction.CommitAsync(cancellationToken);

        return Results.Ok(new TotpConfirmResponse(
            "authenticated",
            issued.AccessToken,
            issued.RefreshToken,
            issued.ExpiresAt,
            issued.SessionId,
            issued.Owner,
            recoveryCodes));
    }

    internal async Task<IResult> RefreshAsync(
        RefreshRequest? request,
        CancellationToken cancellationToken)
    {
        var issued = await sessionService.RefreshAsync(request?.RefreshToken, cancellationToken);
        if (issued is null)
        {
            return Results.Json(
                new ErrorResponse("invalid_refresh_token", "Token de atualização inválido ou revogado."),
                statusCode: StatusCodes.Status401Unauthorized);
        }

        return Results.Ok(new AuthenticatedLoginResponse(
            "authenticated",
            issued.AccessToken,
            issued.RefreshToken,
            issued.ExpiresAt,
            issued.SessionId,
            issued.Owner));
    }

    internal async Task<IResult> ChangePasswordAsync(
        Guid ownerId,
        Guid currentSessionId,
        ChangePasswordRequest? request,
        string clientIp,
        CancellationToken cancellationToken)
    {
        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        await MaybeCleanupExpiredRecordsAsync(connection, cancellationToken);

        var owner = await connection.QuerySingleOrDefaultAsync<OwnerRow>(new CommandDefinition(
            """
            SELECT id AS Id,
                   household_id AS HouseholdId,
                   email AS Email,
                   display_name AS DisplayName,
                   password_hash AS PasswordHash,
                   totp_secret_enc AS TotpSecretEnc,
                   totp_enabled AS TotpEnabled
            FROM identity.owner
            WHERE id = @OwnerId
            """,
            new { OwnerId = ownerId },
            cancellationToken: cancellationToken));

        if (owner is null)
        {
            return Results.Unauthorized();
        }

        var normalizedIp = NormalizeClientIp(clientIp);
        var ipKey = BuildIpRateLimitKey(normalizedIp);
        var emailKey = BuildEmailRateLimitKey(owner.Email);

        if (await IsRateLimitedAsync(connection, ipKey, emailKey, cancellationToken))
        {
            return TooManyRequestsResult();
        }

        if (request is null || string.IsNullOrEmpty(request.CurrentPassword))
        {
            return Results.BadRequest(new ErrorResponse("invalid_request", "Informe a senha atual."));
        }

        if (request.CurrentPassword.Length > PasswordHasher.MaxPasswordLength)
        {
            await RecordAuthAttemptAsync(connection, transaction: null, ipKey, emailKey, succeeded: false, cancellationToken);
            return Results.BadRequest(new ErrorResponse("invalid_current_password", "Senha atual incorreta."));
        }

        var (isStrong, passwordReason) = PasswordPolicy.Validate(request.NewPassword);
        if (!isStrong)
        {
            return Results.BadRequest(new ErrorResponse("weak_password", passwordReason!));
        }

        if (!PasswordHasher.Verify(request.CurrentPassword, owner.PasswordHash))
        {
            await RecordAuthAttemptAsync(connection, transaction: null, ipKey, emailKey, succeeded: false, cancellationToken);
            return Results.BadRequest(new ErrorResponse("invalid_current_password", "Senha atual incorreta."));
        }

        if (string.Equals(request.CurrentPassword, request.NewPassword, StringComparison.Ordinal))
        {
            return Results.BadRequest(new ErrorResponse("same_password", "A nova senha deve ser diferente da senha atual."));
        }

        var newPasswordHash = PasswordHasher.Hash(request.NewPassword!);

        await using var transaction = await connection.BeginTransactionAsync(cancellationToken);

        var updated = await connection.ExecuteAsync(new CommandDefinition(
            """
            UPDATE identity.owner
            SET password_hash = @NewPasswordHash
            WHERE id = @OwnerId
              AND password_hash = @ExpectedCurrentHash
            """,
            new
            {
                OwnerId = ownerId,
                NewPasswordHash = newPasswordHash,
                ExpectedCurrentHash = owner.PasswordHash,
            },
            transaction: transaction,
            cancellationToken: cancellationToken));

        if (updated == 0)
        {
            await transaction.RollbackAsync(cancellationToken);
            return Results.Conflict(new ErrorResponse(
                "password_changed_concurrently",
                "A senha foi alterada simultaneamente. Tente novamente."));
        }

        await connection.ExecuteAsync(new CommandDefinition(
            "DELETE FROM identity.pending_totp_session WHERE owner_id = @OwnerId",
            new { OwnerId = ownerId },
            transaction: transaction,
            cancellationToken: cancellationToken));

        var ownerSummary = new OwnerSummary(owner.Id, owner.HouseholdId, owner.Email, owner.DisplayName);
        var rotation = await sessionService.RotateCurrentSessionAndRevokeOthersAsync(
            connection,
            transaction,
            ownerId,
            currentSessionId,
            ownerSummary,
            cancellationToken);

        if (rotation is null)
        {
            await transaction.RollbackAsync(cancellationToken);
            return Results.Unauthorized();
        }

        await RecordAuthAttemptAsync(connection, transaction, ipKey, emailKey, succeeded: true, cancellationToken);
        await transaction.CommitAsync(cancellationToken);

        return Results.Ok(new ChangePasswordResponse(
            "password_changed",
            rotation.Value.Session.AccessToken,
            rotation.Value.Session.RefreshToken,
            rotation.Value.Session.ExpiresAt,
            rotation.Value.Session.SessionId,
            rotation.Value.RevokedOtherSessions));
    }

    public async Task<OwnerCredentialVerificationStatus> VerifyOwnerCredentialsAsync(
        Guid ownerId,
        Guid householdId,
        string password,
        string totpCode,
        string clientIp,
        CancellationToken cancellationToken = default)
    {
        if (ownerId == Guid.Empty || householdId == Guid.Empty)
        {
            if (password is null || password.Length <= PasswordHasher.MaxPasswordLength)
            {
                PasswordHasher.VerifyDummy(password);
            }

            return OwnerCredentialVerificationStatus.InvalidCredentials;
        }

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var owner = await connection.QuerySingleOrDefaultAsync<OwnerRow>(new CommandDefinition(
            """
            SELECT id AS Id,
                   household_id AS HouseholdId,
                   email AS Email,
                   display_name AS DisplayName,
                   password_hash AS PasswordHash,
                   totp_secret_enc AS TotpSecretEnc,
                   totp_enabled AS TotpEnabled
            FROM identity.owner
            WHERE id = @OwnerId
              AND household_id = @HouseholdId
            """,
            new { OwnerId = ownerId, HouseholdId = householdId },
            cancellationToken: cancellationToken));

        var normalizedIp = NormalizeClientIp(clientIp);
        var ipKey = BuildIpRateLimitKey(normalizedIp);
        var emailKey = owner is not null
            ? BuildEmailRateLimitKey(owner.Email)
            : BuildEmailRateLimitKey(ownerId.ToString("D"));

        if (await IsRateLimitedAsync(connection, ipKey, emailKey, cancellationToken))
        {
            return OwnerCredentialVerificationStatus.RateLimited;
        }

        if (owner is null || string.IsNullOrEmpty(password) || string.IsNullOrWhiteSpace(totpCode))
        {
            if (password is null || password.Length <= PasswordHasher.MaxPasswordLength)
            {
                PasswordHasher.VerifyDummy(password);
            }

            await RecordAuthAttemptAsync(connection, transaction: null, ipKey, emailKey, succeeded: false, cancellationToken);
            return OwnerCredentialVerificationStatus.InvalidCredentials;
        }

        if (password.Length > PasswordHasher.MaxPasswordLength)
        {
            await RecordAuthAttemptAsync(connection, transaction: null, ipKey, emailKey, succeeded: false, cancellationToken);
            return OwnerCredentialVerificationStatus.InvalidCredentials;
        }

        if (!PasswordHasher.Verify(password, owner.PasswordHash))
        {
            await RecordAuthAttemptAsync(connection, transaction: null, ipKey, emailKey, succeeded: false, cancellationToken);
            return OwnerCredentialVerificationStatus.InvalidCredentials;
        }

        if (!owner.TotpEnabled || owner.TotpSecretEnc is null)
        {
            await RecordAuthAttemptAsync(connection, transaction: null, ipKey, emailKey, succeeded: false, cancellationToken);
            return OwnerCredentialVerificationStatus.InvalidCredentials;
        }

        bool validCode;
        long matchedStep;
        var decryptedSecret = await envelopeEncryptor.DecryptAsync(
            owner.HouseholdId,
            owner.TotpSecretEnc,
            OwnerTable,
            TotpSecretColumn,
            owner.Id,
            cancellationToken);
        try
        {
            validCode = TotpService.VerifyCode(decryptedSecret, totpCode, out matchedStep);
        }
        finally
        {
            CryptographicOperations.ZeroMemory(decryptedSecret);
        }

        if (!validCode)
        {
            await RecordAuthAttemptAsync(connection, transaction: null, ipKey, emailKey, succeeded: false, cancellationToken);
            return OwnerCredentialVerificationStatus.InvalidCredentials;
        }

        var claimed = await TryClaimTotpStepAsync(connection, owner.Id, matchedStep, cancellationToken);
        if (!claimed)
        {
            await RecordAuthAttemptAsync(connection, transaction: null, ipKey, emailKey, succeeded: false, cancellationToken);
            return OwnerCredentialVerificationStatus.InvalidCredentials;
        }

        await RecordAuthAttemptAsync(connection, transaction: null, ipKey, emailKey, succeeded: true, cancellationToken);
        return OwnerCredentialVerificationStatus.Valid;
    }

    public async Task PurgeHouseholdAsync(
        Guid householdId,
        NpgsqlConnection connection,
        NpgsqlTransaction transaction,
        CancellationToken cancellationToken = default)
    {
        ArgumentNullException.ThrowIfNull(connection);
        ArgumentNullException.ThrowIfNull(transaction);

        // Remove auth attempt entries linked to purged household owners before cascading household delete.
        await connection.ExecuteAsync(new CommandDefinition(
            """
            DELETE FROM identity.auth_attempt a
            USING identity.owner o
            WHERE o.household_id = @HouseholdId
              AND right(a.client_key, length(o.email) + 1) = ':' || o.email
            """,
            new { HouseholdId = householdId },
            transaction: transaction,
            cancellationToken: cancellationToken));

        await connection.ExecuteAsync(new CommandDefinition(
            "DELETE FROM identity.household WHERE id = @HouseholdId",
            new { HouseholdId = householdId },
            transaction: transaction,
            cancellationToken: cancellationToken));

        // If no households remain in this single-owner instance, also clear IP-scoped auth attempts.
        var hasOtherHouseholds = await connection.ExecuteScalarAsync<bool>(new CommandDefinition(
            "SELECT EXISTS (SELECT 1 FROM identity.household)",
            transaction: transaction,
            cancellationToken: cancellationToken));
        if (!hasOtherHouseholds)
        {
            await connection.ExecuteAsync(new CommandDefinition(
                "DELETE FROM identity.auth_attempt WHERE client_key LIKE 'ip:%'",
                transaction: transaction,
                cancellationToken: cancellationToken));
        }
    }

    public async Task<IReadOnlyList<Guid>> ListHouseholdIdsAsync(CancellationToken cancellationToken = default)
    {
        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var ids = await connection.QueryAsync<Guid>(new CommandDefinition(
            "SELECT id FROM identity.household ORDER BY created_at ASC",
            cancellationToken: cancellationToken));
        return ids.AsList();
    }

    public async Task<HouseholdPrivacyProfile?> GetPrivacyProfileAsync(
        Guid householdId,
        CancellationToken cancellationToken = default)
    {
        if (householdId == Guid.Empty)
        {
            return null;
        }

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var householdName = await connection.QuerySingleOrDefaultAsync<string?>(new CommandDefinition(
            "SELECT name FROM identity.household WHERE id = @HouseholdId",
            new { HouseholdId = householdId },
            cancellationToken: cancellationToken));

        if (householdName is null)
        {
            return null;
        }

        var owners = (await connection.QueryAsync<OwnerPrivacyRow>(new CommandDefinition(
            """
            SELECT display_name AS DisplayName,
                   email AS Email
            FROM identity.owner
            WHERE household_id = @HouseholdId
            """,
            new { HouseholdId = householdId },
            cancellationToken: cancellationToken))).ToList();

        return new HouseholdPrivacyProfile(
            householdName,
            owners.Select(o => o.DisplayName).Where(s => !string.IsNullOrWhiteSpace(s)).ToArray(),
            owners.Select(o => o.Email).Where(s => !string.IsNullOrWhiteSpace(s)).ToArray());
    }

    internal async Task CleanupExpiredRecordsAsync(CancellationToken cancellationToken = default)
    {
        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        await ExecuteCleanupAsync(connection, cancellationToken);
    }

    private async Task<bool> VerifySecondFactorAsync(
        NpgsqlConnection connection,
        OwnerRow owner,
        string? totpCode,
        string? recoveryCode,
        CancellationToken cancellationToken)
    {
        if (!string.IsNullOrWhiteSpace(totpCode))
        {
            if (owner.TotpSecretEnc is null)
            {
                return false;
            }

            bool validCode;
            long matchedStep;
            var decryptedSecret = await envelopeEncryptor.DecryptAsync(
                owner.HouseholdId,
                owner.TotpSecretEnc,
                OwnerTable,
                TotpSecretColumn,
                owner.Id,
                cancellationToken);
            try
            {
                validCode = TotpService.VerifyCode(decryptedSecret, totpCode, out matchedStep);
            }
            finally
            {
                CryptographicOperations.ZeroMemory(decryptedSecret);
            }

            if (!validCode)
            {
                return false;
            }

            return await TryClaimTotpStepAsync(connection, owner.Id, matchedStep, cancellationToken);
        }

        if (!string.IsNullOrWhiteSpace(recoveryCode))
        {
            var normalized = TokenCrypto.NormalizeRecoveryCode(recoveryCode);
            if (string.IsNullOrEmpty(normalized))
            {
                return false;
            }

            var candidateHashes = BuildRecoveryCodeCandidateHashes(normalized);
            var consumedId = await connection.QuerySingleOrDefaultAsync<Guid?>(new CommandDefinition(
                """
                UPDATE identity.recovery_code
                SET used_at = now()
                WHERE id = (
                    SELECT id
                    FROM identity.recovery_code
                    WHERE owner_id = @OwnerId
                      AND code_hash = ANY(@CandidateHashes)
                      AND used_at IS NULL
                    LIMIT 1
                    FOR UPDATE SKIP LOCKED
                )
                RETURNING id
                """,
                new { OwnerId = owner.Id, CandidateHashes = candidateHashes },
                cancellationToken: cancellationToken));

            return consumedId is not null;
        }

        return false;
    }

    private static async Task<bool> TryClaimTotpStepAsync(
        NpgsqlConnection connection,
        Guid ownerId,
        long matchedStep,
        CancellationToken cancellationToken)
    {
        var updated = await connection.ExecuteAsync(new CommandDefinition(
            """
            UPDATE identity.owner
            SET last_totp_step = @MatchedStep
            WHERE id = @OwnerId
              AND (last_totp_step IS NULL OR last_totp_step < @MatchedStep)
            """,
            new { OwnerId = ownerId, MatchedStep = matchedStep },
            cancellationToken: cancellationToken));

        return updated == 1;
    }

    private string HashRecoveryCodeKeyed(string code)
    {
        var normalized = TokenCrypto.NormalizeRecoveryCode(code);
        var bytes = Encoding.UTF8.GetBytes(normalized);
        try
        {
            return keyedHashService.ComputeHash(RecoveryCodeHashPurpose, bytes);
        }
        finally
        {
            CryptographicOperations.ZeroMemory(bytes);
        }
    }

    private string[] BuildRecoveryCodeCandidateHashes(string normalizedCode)
    {
        var bytes = Encoding.UTF8.GetBytes(normalizedCode);
        try
        {
            var keyed = keyedHashService.ComputeCandidateHashes(RecoveryCodeHashPurpose, bytes);
            if (normalizedCode.Length == 8)
            {
                // Keep upgrade compatibility for pre-existing 8-char recovery codes while new codes are 12-char HMAC-SHA256.
                var list = new string[keyed.Count + 1];
                for (var i = 0; i < keyed.Count; i++)
                {
                    list[i] = keyed[i];
                }

                list[keyed.Count] = TokenCrypto.HashToken(normalizedCode);
                return list;
            }

            return keyed as string[] ?? keyed.ToArray();
        }
        finally
        {
            CryptographicOperations.ZeroMemory(bytes);
        }
    }

    private static Task<PendingSessionRow?> QueryPendingSessionAsync(
        NpgsqlConnection connection,
        string tokenHash,
        NpgsqlTransaction? transaction,
        bool lockOwner,
        CancellationToken cancellationToken)
    {
        var sql = lockOwner
            ? """
              SELECT p.id AS PendingSessionId,
                     p.owner_id AS OwnerId,
                     p.device_name AS DeviceName,
                     o.household_id AS HouseholdId,
                     o.email AS Email,
                     o.display_name AS DisplayName,
                     o.totp_secret_enc AS TotpSecretEnc,
                     o.totp_enabled AS TotpEnabled
              FROM identity.pending_totp_session p
              INNER JOIN identity.owner o ON o.id = p.owner_id
              WHERE p.token_hash = @TokenHash
                AND p.expires_at > now()
              FOR UPDATE OF o
              """
            : """
              SELECT p.id AS PendingSessionId,
                     p.owner_id AS OwnerId,
                     p.device_name AS DeviceName,
                     o.household_id AS HouseholdId,
                     o.email AS Email,
                     o.display_name AS DisplayName,
                     o.totp_secret_enc AS TotpSecretEnc,
                     o.totp_enabled AS TotpEnabled
              FROM identity.pending_totp_session p
              INNER JOIN identity.owner o ON o.id = p.owner_id
              WHERE p.token_hash = @TokenHash
                AND p.expires_at > now()
              """;

        return connection.QuerySingleOrDefaultAsync<PendingSessionRow>(new CommandDefinition(
            sql,
            new { TokenHash = tokenHash },
            transaction: transaction,
            cancellationToken: cancellationToken));
    }

    private static async Task<bool> IsRateLimitedAsync(
        NpgsqlConnection connection,
        string ipKey,
        string? emailKey,
        CancellationToken cancellationToken)
    {
        var keys = string.IsNullOrEmpty(emailKey)
            ? new[] { ipKey }
            : new[] { ipKey, emailKey };

        var counts = await connection.QuerySingleAsync<RateLimitCountsRow>(new CommandDefinition(
            """
            SELECT
                COUNT(*) FILTER (WHERE client_key = @IpKey) AS IpFailures,
                COUNT(*) FILTER (WHERE client_key = @EmailKey) AS EmailFailures
            FROM identity.auth_attempt
            WHERE client_key = ANY(@Keys)
              AND succeeded = false
              AND attempted_at >= now() - interval '15 minutes'
            """,
            new
            {
                IpKey = ipKey,
                EmailKey = emailKey ?? string.Empty,
                Keys = keys,
            },
            cancellationToken: cancellationToken));

        return counts.IpFailures >= MaxFailedAttemptsPerIpWindow
            || (!string.IsNullOrEmpty(emailKey) && counts.EmailFailures >= MaxFailedAttemptsPerEmailWindow);
    }

    private static async Task RecordAuthAttemptAsync(
        NpgsqlConnection connection,
        NpgsqlTransaction? transaction,
        string ipKey,
        string? emailKey,
        bool succeeded,
        CancellationToken cancellationToken)
    {
        await connection.ExecuteAsync(new CommandDefinition(
            """
            INSERT INTO identity.auth_attempt (id, client_key, succeeded)
            VALUES (@Id, @ClientKey, @Succeeded)
            """,
            new
            {
                Id = Guid.CreateVersion7(),
                ClientKey = ipKey,
                Succeeded = succeeded,
            },
            transaction: transaction,
            cancellationToken: cancellationToken));

        if (!string.IsNullOrEmpty(emailKey))
        {
            await connection.ExecuteAsync(new CommandDefinition(
                """
                INSERT INTO identity.auth_attempt (id, client_key, succeeded)
                VALUES (@Id, @ClientKey, @Succeeded)
                """,
                new
                {
                    Id = Guid.CreateVersion7(),
                    ClientKey = emailKey,
                    Succeeded = succeeded,
                },
                transaction: transaction,
                cancellationToken: cancellationToken));
        }
    }

    private async Task MaybeCleanupExpiredRecordsAsync(
        NpgsqlConnection connection,
        CancellationToken cancellationToken)
    {
        var nowTicks = DateTime.UtcNow.Ticks;
        var lastTicks = Volatile.Read(ref _lastCleanupUtcTicks);
        if (nowTicks - lastTicks < CleanupIntervalTicks)
        {
            return;
        }

        if (Interlocked.CompareExchange(ref _lastCleanupUtcTicks, nowTicks, lastTicks) != lastTicks)
        {
            return;
        }

        try
        {
            await ExecuteCleanupAsync(connection, cancellationToken);
        }
        catch (NpgsqlException)
        {
            // Best-effort maintenance; never fail an auth request because of periodic cleanup.
        }
    }

    private static async Task ExecuteCleanupAsync(
        NpgsqlConnection connection,
        CancellationToken cancellationToken)
    {
        await connection.ExecuteAsync(new CommandDefinition(
            "DELETE FROM identity.auth_attempt WHERE attempted_at < now() - interval '24 hours'",
            cancellationToken: cancellationToken));

        await connection.ExecuteAsync(new CommandDefinition(
            "DELETE FROM identity.pending_totp_session WHERE expires_at < now()",
            cancellationToken: cancellationToken));

        await connection.ExecuteAsync(new CommandDefinition(
            "DELETE FROM identity.used_refresh_token WHERE used_at < now() - interval '30 days'",
            cancellationToken: cancellationToken));
    }

    private string ResolveProviderMode()
    {
        var explicitMode = configuration["Banking:ProviderMode"]?.Trim().ToLowerInvariant();
        if (explicitMode is "pluggy" or "synthetic")
        {
            return explicitMode;
        }

        var clientId = configuration["PLUGGY_CLIENT_ID"] ?? configuration["Pluggy:ClientId"];
        var clientSecret = ResolvePluggyClientSecret();

        return !string.IsNullOrWhiteSpace(clientId) && !string.IsNullOrWhiteSpace(clientSecret)
            ? "pluggy"
            : "synthetic";
    }

    private string? ResolvePluggyClientSecret()
    {
        var secretFile = configuration["PLUGGY_CLIENT_SECRET_FILE"] ?? configuration["Pluggy:ClientSecretFile"];
        if (!string.IsNullOrWhiteSpace(secretFile))
        {
            var path = secretFile.Trim();
            if (File.Exists(path))
            {
                var fromFile = File.ReadAllText(path).Trim();
                if (!string.IsNullOrWhiteSpace(fromFile))
                {
                    return fromFile;
                }
            }
        }

        return configuration["PLUGGY_CLIENT_SECRET"] ?? configuration["Pluggy:ClientSecret"];
    }

    private static IResult UnauthorizedCredentialsResult() =>
        Results.Json(InvalidCredentialsError, statusCode: StatusCodes.Status401Unauthorized);

    private static IResult TooManyRequestsResult() =>
        Results.Json(RateLimitedError, statusCode: StatusCodes.Status429TooManyRequests);

    private static string NormalizeClientIp(string? clientIp) =>
        string.IsNullOrWhiteSpace(clientIp) ? "local" : clientIp.Trim();

    private static string BuildIpRateLimitKey(string normalizedIp) =>
        $"ip:{normalizedIp}";

    private static string? BuildEmailRateLimitKey(string normalizedEmail) =>
        string.IsNullOrEmpty(normalizedEmail) ? null : $"email:{normalizedEmail}";

    private static string NormalizeEmail(string? email) =>
        string.IsNullOrWhiteSpace(email) ? string.Empty : email.Trim().ToLowerInvariant();

    private static bool IsValidEmail(string normalizedEmail)
    {
        if (string.IsNullOrEmpty(normalizedEmail) || normalizedEmail.Length > 254)
        {
            return false;
        }

        foreach (var ch in normalizedEmail)
        {
            if (char.IsWhiteSpace(ch))
            {
                return false;
            }
        }

        if (!MailAddress.TryCreate(normalizedEmail, out var address))
        {
            return false;
        }

        return string.Equals(address.Address, normalizedEmail, StringComparison.Ordinal)
            && address.Host.Contains('.')
            && !address.Host.StartsWith('.')
            && !address.Host.EndsWith('.');
    }

    private static string NormalizeDeviceName(string? deviceName)
    {
        if (string.IsNullOrWhiteSpace(deviceName))
        {
            return DefaultDeviceName;
        }

        var trimmed = deviceName.Trim();
        return trimmed.Length <= 120 ? trimmed : trimmed[..120];
    }

    private sealed class OwnerRow
    {
        public Guid Id { get; init; }
        public Guid HouseholdId { get; init; }
        public string Email { get; init; } = string.Empty;
        public string DisplayName { get; init; } = string.Empty;
        public string PasswordHash { get; init; } = string.Empty;
        public byte[]? TotpSecretEnc { get; init; }
        public bool TotpEnabled { get; init; }
    }

    private sealed class OwnerPrivacyRow
    {
        public string DisplayName { get; init; } = string.Empty;
        public string Email { get; init; } = string.Empty;
    }

    private sealed class PendingSessionRow
    {
        public Guid PendingSessionId { get; init; }
        public Guid OwnerId { get; init; }
        public string DeviceName { get; init; } = string.Empty;
        public Guid HouseholdId { get; init; }
        public string Email { get; init; } = string.Empty;
        public string DisplayName { get; init; } = string.Empty;
        public byte[]? TotpSecretEnc { get; init; }
        public bool TotpEnabled { get; init; }
    }

    private sealed class RateLimitCountsRow
    {
        public long IpFailures { get; init; }
        public long EmailFailures { get; init; }
    }
}
