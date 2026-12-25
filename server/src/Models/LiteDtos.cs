namespace WeredaConnect.Server.Models;

/// <summary>WC-281 (lite-mode.md section 3): the body of <c>POST /contact/reveal</c>.</summary>
public sealed record ContactRevealRequest
{
    /// <summary><c>crop</c> or <c>trip</c>.</summary>
    public string? ListingType { get; init; }

    public string? ListingId { get; init; }
}

/// <summary>
/// WC-281 (lite-mode.md section 3): the one phone number a buyer asked for. The only response that
/// carries a listing owner's phone, and only for the listing named in the request.
/// </summary>
public sealed record ContactRevealResponse
{
    public required string ListingType { get; init; }
    public required string ListingId { get; init; }
    public required string OwnerId { get; init; }
    public required string DisplayName { get; init; }
    public required string Phone { get; init; }
}
