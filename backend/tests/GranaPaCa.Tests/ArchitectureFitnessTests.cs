using System.Reflection;
using ArchUnitNET.Domain;
using ArchUnitNET.Loader;
using ArchUnitNET.xUnitV3;
using GranaPaCa.Api;
using static ArchUnitNET.Fluent.ArchRuleDefinition;
using Assembly = System.Reflection.Assembly;

namespace GranaPaCa.Tests;

public sealed class ArchitectureFitnessTests
{
    private const string ModulePrefix = "GranaPaCa.Modules.";

    private static readonly Assembly ApiAssembly = typeof(Program).Assembly;

    private static readonly Assembly[] Modules = ApiAssembly.GetReferencedAssemblies()
        .Where(reference => reference.Name!.StartsWith(ModulePrefix, StringComparison.Ordinal))
        .Select(Assembly.Load)
        .ToArray();

    private static readonly Architecture Architecture =
        new ArchLoader().LoadAssemblies([ApiAssembly, .. Modules]).Build();

    private static readonly string[] ContractForbiddenPrefixes =
    [
        "Dapper",
        "Microsoft.AspNetCore",
        "System.Net.Http"
    ];

    private static readonly string[] PureCoreForbiddenPrefixes =
    [
        "Npgsql",
        .. ContractForbiddenPrefixes
    ];

    private static readonly string[] PureCoreTypeNames =
    [
        "PacocaDeterministicEngine",
        "PrivacyPseudonymizer",
        "TaxonomyConstants",
        "ProfileCatalog",
        "PasswordHasher",
        "TokenCrypto",
        "TotpService",
        "MasterKeyRing"
    ];

    [Fact]
    public void Modules_do_not_depend_on_api_host()
    {
        Assert.Equal(8, Modules.Length);

        foreach (var module in Modules)
        {
            Types().That().ResideInAssembly(module)
                .Should().NotDependOnAny(Types().That().ResideInAssembly(ApiAssembly))
                .Because("modules must remain independent from the GranaPaCa.Api host")
                .Check(Architecture);
        }
    }

    [Fact]
    public void Module_dependencies_form_an_acyclic_graph()
    {
        Assert.Equal(8, Modules.Length);

        var moduleNames = Modules
            .Select(module => module.GetName().Name!)
            .ToHashSet(StringComparer.Ordinal);

        var adjacency = Modules.ToDictionary(
            module => module.GetName().Name!,
            module => module.GetReferencedAssemblies()
                .Select(reference => reference.Name!)
                .Where(moduleNames.Contains)
                .ToArray(),
            StringComparer.Ordinal);

        var visiting = new HashSet<string>(StringComparer.Ordinal);
        var visited = new HashSet<string>(StringComparer.Ordinal);
        var cycles = new List<string>();

        void Visit(string current, List<string> path)
        {
            if (visited.Contains(current))
            {
                return;
            }

            if (!visiting.Add(current))
            {
                var start = path.IndexOf(current);
                cycles.Add(string.Join(" -> ", [.. path.Skip(start), current]));
                return;
            }

            path.Add(current);
            foreach (var dependency in adjacency[current])
            {
                Visit(dependency, path);
            }

            path.RemoveAt(path.Count - 1);
            visiting.Remove(current);
            visited.Add(current);
        }

        foreach (var name in moduleNames.Order(StringComparer.Ordinal))
        {
            Visit(name, []);
        }

        Assert.True(cycles.Count == 0, $"Cyclic module dependencies detected: {string.Join("; ", cycles)}");
    }

    [Fact]
    public void Module_contracts_do_not_depend_on_dapper_aspnetcore_or_http()
    {
        var contractTypes = Architecture.Types
            .Where(type => type.Namespace.FullName.StartsWith(ModulePrefix, StringComparison.Ordinal)
                && (type.Namespace.FullName.EndsWith(".Contracts", StringComparison.Ordinal)
                    || type.Namespace.FullName.Contains(".Contracts.", StringComparison.Ordinal)))
            .ToArray();

        Assert.NotEmpty(contractTypes);

        var violations = FindForbiddenDependencies(contractTypes, ContractForbiddenPrefixes);
        Assert.True(violations.Count == 0, $"Contract layer violations:{Environment.NewLine}{string.Join(Environment.NewLine, violations)}");
    }

    [Fact]
    public void Pure_parsers_and_core_rules_do_not_depend_on_infrastructure()
    {
        var pureTypes = Architecture.Types
            .Where(type => type.Namespace.FullName.StartsWith(ModulePrefix, StringComparison.Ordinal)
                && (type.Name.EndsWith("Parser", StringComparison.Ordinal)
                    || PureCoreTypeNames.Contains(type.Name, StringComparer.Ordinal)))
            .ToArray();

        Assert.NotEmpty(pureTypes);
        Assert.True(pureTypes.Length >= PureCoreTypeNames.Length, $"Expected at least {PureCoreTypeNames.Length} pure types, found {pureTypes.Length}.");

        var violations = FindForbiddenDependencies(pureTypes, PureCoreForbiddenPrefixes);
        Assert.True(violations.Count == 0, $"Pure core violations:{Environment.NewLine}{string.Join(Environment.NewLine, violations)}");
    }

    private static List<string> FindForbiddenDependencies(IEnumerable<IType> types, string[] forbiddenPrefixes)
    {
        var violations = new List<string>();

        foreach (var type in types.OrderBy(t => t.FullName, StringComparer.Ordinal))
        {
            foreach (var dependency in type.Dependencies)
            {
                var target = dependency.Target.FullName;
                if (forbiddenPrefixes.Any(prefix =>
                        string.Equals(target, prefix, StringComparison.Ordinal)
                        || target.StartsWith($"{prefix}.", StringComparison.Ordinal)))
                {
                    violations.Add($"{type.FullName} -> {target}");
                }
            }
        }

        return violations.Distinct(StringComparer.Ordinal).ToList();
    }
}
