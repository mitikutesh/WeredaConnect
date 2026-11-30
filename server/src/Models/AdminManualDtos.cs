namespace WeredaConnect.Server.Models;

/// <summary>One entry of the administrator manual's chapter list (<c>GET /admin/manual/index</c>).</summary>
public sealed record AdminManualChapterSummary
{
    /// <summary>The slug to read it by: <c>contents</c>, <c>04-orders</c>, <c>api-endpoints</c>.</summary>
    public required string Slug { get; init; }

    /// <summary>The chapter's first heading.</summary>
    public required string Title { get; init; }
}

/// <summary><c>GET /admin/manual/index</c>: every chapter of the manual in reading order.</summary>
public sealed record AdminManualChapterListResponse
{
    public required List<AdminManualChapterSummary> Chapters { get; init; }
}

/// <summary><c>GET /admin/manual/{slug}</c>: one chapter of the manual as markdown.</summary>
public sealed record AdminManualChapterResponse
{
    public required string Slug { get; init; }

    public required string Title { get; init; }

    public required string Markdown { get; init; }
}
