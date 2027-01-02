namespace WeredaConnect.Server.RateLimiting;

/// <summary>
/// Repository for rate limit entries in DynamoDB.
/// Uses atomic counters and TTL for auto-cleanup.
/// </summary>
public interface IRateLimitRepository
{
    /// <summary>
    /// Get the current rate limit entry for a key. Returns null if no entry exists.
    /// </summary>
    Task<RateLimitEntry?> GetAsync(string key);

    /// <summary>
    /// Atomically increment the counter for a key.
    /// Creates the entry if it doesn't exist and anchors the TTL to the first
    /// request in the window (via <c>if_not_exists</c>) so the window is fixed,
    /// not sliding. Returns the new count after increment.
    /// </summary>
    Task<int> IncrementAsync(string key, int ttlSeconds);

    /// <summary>
    /// Atomically add one to the counter only while it is below <paramref name="limit"/>
    /// (one conditional update, so parallel callers can never take it past the limit).
    /// Returns false, and changes nothing, when the counter already reached the limit.
    /// The TTL is anchored to the first increment, as in <see cref="IncrementAsync"/>.
    /// </summary>
    Task<bool> TryIncrementBelowAsync(string key, int limit, int ttlSeconds);

    /// <summary>
    /// Give back one unit taken with <see cref="TryIncrementBelowAsync"/> (the counted action
    /// did not happen). Never takes the counter below zero; a missing row is left alone.
    /// </summary>
    Task DecrementAsync(string key);

    /// <summary>
    /// Set a lockout on a key with a specific unlock time.
    /// </summary>
    Task SetLockAsync(string key, string lockedUntil, int ttlSeconds);

    /// <summary>
    /// Delete a rate limit entry (used to reset counters on success).
    /// </summary>
    Task DeleteAsync(string key);
}
