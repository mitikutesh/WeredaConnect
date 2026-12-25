/// WC-281: the `user_block` sync entity (`specs/contracts/lite-mode.md`
/// section 5). A user blocks another: the blocked user can no longer message
/// them (`MESSAGE_BLOCKED`) or reveal the number behind their listings
/// (`CONTACT_BLOCKED`). `create` blocks, `delete` unblocks; the entity id is
/// the blocked user's id. The server keeps the list on the blocker's own
/// user row and returns it as `blockedUserIds` on `GET /user/profile`.
library;

/// The sync entity type.
const String userBlockEntityType = 'user_block';

/// The most users one user may block (the server's limit).
const int userBlockLimit = 200;

/// The `data` of a `user_block` operation. The entity id already names the
/// blocked user; the body repeats it so the operation reads on its own.
Map<String, dynamic> userBlockData(String blockedUserId) =>
    {'blockedUserId': blockedUserId};
