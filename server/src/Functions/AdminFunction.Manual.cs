using WeredaConnect.Server.Generated;
using WeredaConnect.Server.Helpers;
using WeredaConnect.Server.Models;

namespace WeredaConnect.Server.Functions;

/// <summary>
/// GET /admin/manual/{slug}: the administrator manual for the admin console's Manual page. The
/// console is a public site, so the manual (fraud rules, thresholds, security limits) is served
/// here behind the admin authorizer and never bundled into its JavaScript. The text is compiled in
/// from <c>docs/manual</c> (<see cref="AdminManualContent"/>); no table is read.
/// </summary>
public partial class AdminFunction
{
    /// <summary>The slug that answers the chapter list instead of a chapter.</summary>
    internal const string ManualIndexSlug = "index";

    /// <summary>
    /// <c>index</c> answers the chapter list; a known slug answers that chapter's markdown; any
    /// other slug is <c>404 ADMIN_022</c>. Admin group only, like the dispute evidence and the trail
    /// (<c>403 ADMIN_001</c>).
    /// </summary>
    private static APIGatewayProxyResponse HandleManualChapter(string slug, APIGatewayProxyRequest request)
    {
        if (!AdminAuthHelper.IsInAdminGroup(request))
        {
            return AdminAuthHelper.Forbidden();
        }

        if (string.Equals(slug, ManualIndexSlug, StringComparison.Ordinal))
        {
            var list = new AdminManualChapterListResponse
            {
                Chapters = AdminManualContent.Entries
                    .Select(e => new AdminManualChapterSummary { Slug = e.Slug, Title = e.Title })
                    .ToList()
            };
            return LambdaResponse.Ok(list, AppJsonContext.Default.AdminManualChapterListResponse);
        }

        foreach (var entry in AdminManualContent.Entries)
        {
            if (string.Equals(entry.Slug, slug, StringComparison.Ordinal))
            {
                var chapter = new AdminManualChapterResponse
                {
                    Slug = entry.Slug,
                    Title = entry.Title,
                    Markdown = entry.Markdown
                };
                return LambdaResponse.Ok(chapter, AppJsonContext.Default.AdminManualChapterResponse);
            }
        }

        return LambdaResponse.Error(404, "ADMIN_022", "Manual chapter not found.");
    }
}
