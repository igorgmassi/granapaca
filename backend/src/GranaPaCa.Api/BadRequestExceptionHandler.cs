using Microsoft.AspNetCore.Diagnostics;
using Microsoft.AspNetCore.Mvc;

namespace GranaPaCa.Api;

/// <summary>
/// Converts BadHttpRequestException (including malformed JSON, NUL bytes, and RequestSizeLimit violations)
/// into consistent RFC 9457 ProblemDetails responses in all environments.
/// </summary>
internal sealed class BadRequestExceptionHandler(IProblemDetailsService problemDetailsService) : IExceptionHandler
{
    public async ValueTask<bool> TryHandleAsync(
        HttpContext httpContext,
        Exception exception,
        CancellationToken cancellationToken)
    {
        if (exception is not BadHttpRequestException badRequest)
        {
            return false;
        }

        var statusCode = badRequest.StatusCode is >= 400 and < 500
            ? badRequest.StatusCode
            : StatusCodes.Status400BadRequest;

        httpContext.Response.StatusCode = statusCode;

        var isPayloadTooLarge = statusCode == StatusCodes.Status413PayloadTooLarge;
        var problem = new ProblemDetails
        {
            Status = statusCode,
            Title = isPayloadTooLarge ? "Requisição excede o tamanho permitido" : "Requisição inválida",
            Detail = isPayloadTooLarge
                ? "O tamanho do corpo da requisição excede o limite máximo permitido."
                : "Os dados enviados na requisição são inválidos ou contêm caracteres não permitidos.",
            Extensions =
            {
                ["code"] = isPayloadTooLarge ? "payload_too_large" : "invalid_request",
            },
        };

        await problemDetailsService.WriteAsync(new ProblemDetailsContext
        {
            HttpContext = httpContext,
            ProblemDetails = problem,
            Exception = exception,
        });

        return true;
    }
}
