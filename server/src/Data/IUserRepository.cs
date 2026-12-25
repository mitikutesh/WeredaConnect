using WeredaConnect.Server.Models;
using WeredaConnect.Server.Services;

namespace WeredaConnect.Server.Data;

/// <summary>
/// Repository interface for user entity persistence in DynamoDB.
/// </summary>
public interface IUserRepository
{
    /// <summary>
    /// Create a new user. Fails if userId already exists.
    /// </summary>
    Task<AuthResult<UserDto>> CreateUserAsync(UserDto user);

    /// <summary>
    /// Get a user by primary key (userId).
    /// </summary>
    Task<UserDto?> GetUserByIdAsync(string userId);

    /// <summary>
    /// Get a user by primary key with a strongly consistent read when <paramref name="consistentRead"/>
    /// is true. ACC-02: the refusals for a deleting account read the row this way, so a write that
    /// races the start of a deletion sees it.
    /// </summary>
    Task<UserDto?> GetUserByIdAsync(string userId, bool consistentRead);

    /// <summary>
    /// Get a user by phone number via PhoneIndex GSI.
    /// </summary>
    Task<UserDto?> GetUserByPhoneAsync(string phone);

    /// <summary>
    /// Update a user with optimistic concurrency (version check). Refused like a version conflict
    /// once the row carries <c>deletionState</c> (ACC-02).
    /// </summary>
    Task<AuthResult<UserDto>> UpdateUserAsync(UserDto user, int expectedVersion);

    /// <summary>
    /// FUP-317: <see cref="UpdateUserAsync"/> and one transaction-audit row (<paramref name="auditEntry"/>) in one
    /// transaction, so the change never lands without its row. The row is never written over an existing one; a
    /// version conflict, a deleting account or a taken audit key is the same conflict as in
    /// <see cref="UpdateUserAsync"/>, and nothing is written. Without a transaction-audit table configured it is
    /// <see cref="UpdateUserAsync"/> alone.
    /// </summary>
    Task<AuthResult<UserDto>> UpdateUserWithAuditAsync(UserDto user, int expectedVersion, Dictionary<string, object> auditEntry);

    /// <summary>
    /// Find a user by Fayda ID. Returns null if no user has this Fayda ID linked.
    /// Uses a table scan with filter — acceptable for duplicate check during registration.
    /// </summary>
    Task<UserDto?> GetUserByFaydaIdAsync(string faydaId);

    /// <summary>
    /// Remove a profile row. Used only to replace an unconfirmed registration
    /// (phone never verified); never for confirmed accounts.
    /// </summary>
    Task DeleteUserAsync(string userId);

    /// <summary>
    /// The phone numbers of these users in one batched read (BatchGetItem, phone attribute only).
    /// Users with no row or no phone are left out, and so are keys DynamoDB still left unprocessed
    /// after a few retries: a caller shows no phone rather than failing.
    /// </summary>
    Task<IReadOnlyDictionary<string, string>> GetPhoneNumbersAsync(IReadOnlyCollection<string> userIds);

    /// <summary>
    /// ESC-21: the preferred languages (<c>am</c>, <c>om</c>, <c>en</c>) of these users in one batched
    /// read, for the push text. Same contract as <see cref="GetPhoneNumbersAsync"/>: a user with no row
    /// or no language is left out, and the caller falls back to the default language.
    /// </summary>
    Task<IReadOnlyDictionary<string, string>> GetPreferredLanguagesAsync(IReadOnlyCollection<string> userIds);

    /// <summary>
    /// WC-281 (lite-mode.md section 5): adds <paramref name="blockedUserId"/> to the user's block list
    /// (<c>blockedUserIds</c>, a string set) in one conditional write: never on a deleting or deleted
    /// account, and never past <paramref name="maxBlocked"/> entries. Blocking a user already on the
    /// list succeeds and changes nothing. The profile version is not moved (the list is not profile text).
    /// </summary>
    Task<UserBlockResult> BlockUserAsync(string userId, string blockedUserId, int maxBlocked);

    /// <summary>
    /// WC-281: removes <paramref name="blockedUserId"/> from the user's block list. True when the row
    /// exists (whether or not the id was on the list), false when there is no such live account.
    /// </summary>
    Task<bool> UnblockUserAsync(string userId, string blockedUserId);

    /// <summary>
    /// WC-281: the phone number and the block list of many users in one batched read. A user with no
    /// row, no phone, or whose key could not be read is left out, so a caller that needs both parties
    /// of a request shows no phone when either is missing.
    /// </summary>
    Task<IReadOnlyDictionary<string, UserContactCard>> GetContactCardsAsync(IReadOnlyCollection<string> userIds);
}

/// <summary>WC-281: what <see cref="IUserRepository.GetContactCardsAsync"/> reads of one user.</summary>
public sealed record UserContactCard(string Phone, IReadOnlySet<string> BlockedUserIds);

/// <summary>WC-281: the outcome of <see cref="IUserRepository.BlockUserAsync"/>.</summary>
public enum UserBlockResult
{
    /// <summary>The id is on the list now (it may have been there before).</summary>
    Blocked,

    /// <summary>The list already holds the maximum; nothing was written.</summary>
    ListFull,

    /// <summary>No live account row; nothing was written.</summary>
    AccountGone
}
