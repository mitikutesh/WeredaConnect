using System.Text.Json;
using System.Text.RegularExpressions;
using Amazon.DynamoDBv2;
using Amazon.Lambda.APIGatewayEvents;
using Amazon.Lambda.TestUtilities;
using FluentAssertions;
using NSubstitute;
using WeredaConnect.Server.Functions;
using WeredaConnect.Server.Generated;
using Xunit;

namespace WeredaConnect.Server.Tests.Functions;

/// <summary>
/// GET /admin/manual/{slug}: the administrator manual for the admin console, admin group only.
/// The text is compiled in from docs/manual by docs/manual/scripts/gen-admin-manual.mjs; the last
/// test fails when the docs changed and the generated file was not rebuilt.
/// </summary>
public class AdminFunctionManualTests
{
    private const string ForbiddenBody = "{\"error\":{\"code\":\"ADMIN_001\",\"message\":\"Admin access required.\"}}";
    private const string NotFoundBody = "{\"error\":{\"code\":\"ADMIN_022\",\"message\":\"Manual chapter not found.\"}}";

    private readonly IAmazonDynamoDB _db = Substitute.For<IAmazonDynamoDB>();
    private readonly TestLambdaContext _context = new();

    private AdminFunction Function() => new(_db, "users-test");

    // ===== Chapter list =====

    [Fact]
    public async Task Index_ListsEveryChapterInReadingOrder_WithoutTheText()
    {
        var response = await Function().FunctionHandler(Request("index", AdminGroup()), _context);

        response.StatusCode.Should().Be(200);
        var chapters = JsonDocument.Parse(response.Body).RootElement.GetProperty("chapters");
        chapters.GetArrayLength().Should().Be(AdminManualContent.Entries.Length);
        var first = chapters[0];
        first.GetProperty("slug").GetString().Should().Be("contents");
        first.GetProperty("title").GetString().Should().Be(AdminManualContent.Entries[0].Title);
        first.TryGetProperty("markdown", out _).Should().BeFalse();
        chapters.EnumerateArray().Select(c => c.GetProperty("slug").GetString())
            .Should().Equal(AdminManualContent.Entries.Select(e => e.Slug));
        chapters.EnumerateArray().Select(c => c.GetProperty("slug").GetString())
            .Should().Contain("04-orders").And.NotContain("index");
        // Nothing is read from a table.
        _db.ReceivedCalls().Should().BeEmpty();
    }

    // ===== One chapter =====

    [Fact]
    public async Task AKnownSlug_AnswersThatChaptersMarkdown()
    {
        var response = await Function().FunctionHandler(Request("04-orders", AdminGroup()), _context);

        response.StatusCode.Should().Be(200);
        var chapter = JsonDocument.Parse(response.Body).RootElement;
        chapter.GetProperty("slug").GetString().Should().Be("04-orders");
        chapter.GetProperty("title").GetString().Should().Be(AdminManualContent.Entries.Single(e => e.Slug == "04-orders").Title);
        var markdown = chapter.GetProperty("markdown").GetString();
        markdown.Should().StartWith("# ");
        markdown.Should().Be(AdminManualContent.Entries.Single(e => e.Slug == "04-orders").Markdown);
        response.Headers["Cache-Control"].Should().Be("no-store");
    }

    [Fact]
    public async Task TheContentsPage_IsServedByItsSlug()
    {
        var response = await Function().FunctionHandler(Request("contents", AdminGroup()), _context);

        response.StatusCode.Should().Be(200);
        JsonDocument.Parse(response.Body).RootElement.GetProperty("markdown").GetString()
            .Should().Contain("](./01-system-overview.md)");
    }

    [Theory]
    [InlineData("99-missing")]
    [InlineData("04-ORDERS")]
    [InlineData("04-orders.md")]
    [InlineData("..")]
    public async Task AnUnknownSlug_Is404Admin022(string slug)
    {
        var response = await Function().FunctionHandler(Request(slug, AdminGroup()), _context);

        response.StatusCode.Should().Be(404);
        response.Body.Should().Be(NotFoundBody);
    }

    // ===== Who may read it =====

    [Fact]
    public async Task ARoleClaimAdminOutsideTheAdminGroup_GetsTheAdminRefusal()
    {
        // A role claim can be set on a marketplace profile; the group only in the admin pool.
        var response = await Function().FunctionHandler(
            Request("04-orders", new APIGatewayCustomAuthorizerContext { { "sub", "admin-1" }, { "role", "admin" } }),
            _context);

        response.StatusCode.Should().Be(403);
        response.Body.Should().Be(ForbiddenBody);
    }

    [Theory]
    [InlineData("farmer")]
    [InlineData("trucker")]
    [InlineData("buyer")]
    public async Task AMarketplaceUser_GetsTheAdminRefusal_ForTheListAndAChapter(string role)
    {
        var caller = new APIGatewayCustomAuthorizerContext { { "sub", "user-1" }, { "role", role } };

        var list = await Function().FunctionHandler(Request("index", caller), _context);
        var chapter = await Function().FunctionHandler(Request("09-fraud-detection-and-review", caller), _context);

        list.StatusCode.Should().Be(403);
        list.Body.Should().Be(ForbiddenBody);
        chapter.StatusCode.Should().Be(403);
        chapter.Body.Should().Be(ForbiddenBody);
    }

    [Fact]
    public async Task APostToTheManual_IsNotAnEndpoint()
    {
        var request = Request("index", AdminGroup());
        request.HttpMethod = "POST";

        var response = await Function().FunctionHandler(request, _context);

        response.StatusCode.Should().Be(404);
        JsonDocument.Parse(response.Body).RootElement.GetProperty("error").GetProperty("code").GetString()
            .Should().Be("ADMIN_002");
    }

    // ===== The generated file matches docs/manual =====

    [Fact]
    public void TheGeneratedManual_MatchesTheDocs_RunBuildAdminManualWhenThisFails()
    {
        var manual = ManualDirectory();
        var expected = new List<(string Slug, string Title, string Markdown)>
        {
            Entry("contents", Path.Combine(manual, "admin", "index.md"))
        };
        expected.AddRange(Directory.GetFiles(Path.Combine(manual, "admin"), "*.md")
            .Select(Path.GetFileName)
            .Where(name => Regex.IsMatch(name!, @"^\d{2}-.+\.md$"))
            .OrderBy(name => name, StringComparer.Ordinal)
            .Select(name => Entry(name![..^3], Path.Combine(manual, "admin", name))));
        foreach (var (slug, file) in new[] { ("api-endpoints", "endpoints.md"), ("api-sync-operations", "sync-operations.md") })
        {
            var path = Path.Combine(manual, "api", file);
            if (File.Exists(path) && !string.IsNullOrWhiteSpace(ReadMarkdown(path)))
            {
                expected.Add(Entry(slug, path));
            }
        }

        const string Hint = "server/src/Generated/AdminManualContent.g.cs is stale: run `npm run build:admin-manual` in docs/manual";
        AdminManualContent.Entries.Select(e => e.Slug).Should().Equal(expected.Select(e => e.Slug), Hint);
        foreach (var (entry, want) in AdminManualContent.Entries.Zip(expected))
        {
            entry.Title.Should().Be(want.Title, $"{Hint} ({want.Slug} title)");
            (entry.Markdown == want.Markdown).Should().BeTrue($"{Hint} ({want.Slug} text)");
        }
    }

    private static (string Slug, string Title, string Markdown) Entry(string slug, string path)
    {
        var markdown = ReadMarkdown(path);
        var heading = Regex.Match(markdown, "^# +(.+)$", RegexOptions.Multiline);
        return (slug, heading.Success ? heading.Groups[1].Value.Trim() : slug, markdown);
    }

    /// <summary>As the generator reads a file: no BOM, LF line endings.</summary>
    private static string ReadMarkdown(string path)
        => File.ReadAllText(path).TrimStart('﻿').Replace("\r\n", "\n").Replace('\r', '\n');

    /// <summary><c>docs/manual</c>, found by walking up from the test output to the repository root.</summary>
    private static string ManualDirectory()
    {
        for (var dir = new DirectoryInfo(AppContext.BaseDirectory); dir != null; dir = dir.Parent)
        {
            var candidate = Path.Combine(dir.FullName, "docs", "manual");
            if (File.Exists(Path.Combine(candidate, "admin", "index.md")))
            {
                return candidate;
            }
        }

        throw new InvalidOperationException("docs/manual not found above the test output directory.");
    }

    private static APIGatewayCustomAuthorizerContext AdminGroup()
        => new() { { "sub", "admin-1" }, { "cognito:groups", "admin" } };

    private static APIGatewayProxyRequest Request(string slug, APIGatewayCustomAuthorizerContext authorizer) => new()
    {
        HttpMethod = "GET",
        Path = $"/admin/manual/{slug}",
        Resource = "/admin/manual/{slug}",
        PathParameters = new Dictionary<string, string> { ["slug"] = slug },
        RequestContext = new APIGatewayProxyRequest.ProxyRequestContext { Authorizer = authorizer }
    };
}
