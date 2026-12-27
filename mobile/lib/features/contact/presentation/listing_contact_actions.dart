import 'package:flutter/material.dart';

import 'package:wereda_connect/core/network/api_client.dart';
import 'package:wereda_connect/core/utils/party_name.dart';
import 'package:wereda_connect/features/contact/data/contact_reveal_repository.dart';
import 'package:wereda_connect/features/messaging/presentation/screens/conversation_screen.dart';
import 'package:wereda_connect/shared/l10n/app_localizations.dart';
import 'package:wereda_connect/shared/theme/app_theme.dart';
import 'package:wereda_connect/shared/widgets/contact_actions_sheet.dart';

String _revealFailureText(
  AppLocalizations l10n,
  ContactRevealFailure failure,
) =>
    switch (failure) {
      ContactRevealFailure.offline => l10n.liteContactOfflineFirst,
      ContactRevealFailure.rateLimited => l10n.liteContactRateLimited,
      ContactRevealFailure.blocked => l10n.liteContactBlocked,
      ContactRevealFailure.notFound => l10n.liteContactNotFound,
      ContactRevealFailure.forbidden => l10n.liteChatBuyersOnly,
      ContactRevealFailure.accountHeld => l10n.fraudAccountHeld,
      ContactRevealFailure.busy => l10n.liteContactBusy,
      ContactRevealFailure.unavailable => l10n.liteContactUnavailable,
      ContactRevealFailure.failed => l10n.liteContactFailed,
    };

/// The disclaimer before a first reveal; true when the buyer goes on.
Future<bool> _confirmRevealDisclaimer(
  BuildContext context,
  AppLocalizations l10n,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      key: const Key('lite_contact_disclaimer'),
      title: Text(l10n.liteContactRevealTitle),
      content: Text(l10n.liteDisclaimer),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const Key('lite_contact_show_number'),
          onPressed: () => Navigator.pop(dialogContext, true),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
          child: Text(l10n.liteShowNumber),
        ),
      ],
    ),
  );
  return confirmed == true;
}

/// Shows the number behind a listing to the buyer [buyerId] in the contact
/// sheet (Call, Copy, Message): the one already on the device, else the
/// server's (`POST /contact/reveal`), after the disclaimer on a first
/// reveal. A refusal, or a first reveal with no network, is a snackbar in
/// plain words. Used on a listing and, for a request the farmer has not
/// accepted yet, on the request (lite-mode.md 1.1.0).
Future<void> revealListingContact(
  BuildContext context, {
  required ContactRevealRepository repository,
  required String buyerId,
  required String listingType,
  required String listingId,
  required String ownerName,
  VoidCallback? onMessage,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final messenger = ScaffoldMessenger.of(context);
  try {
    var contact = await repository.cached(
      userId: buyerId,
      listingType: listingType,
      listingId: listingId,
    );
    if (contact == null) {
      if (!await repository.disclaimerSeen(buyerId)) {
        if (!context.mounted ||
            !await _confirmRevealDisclaimer(context, l10n)) {
          return;
        }
        await repository.markDisclaimerSeen(buyerId);
      }
      contact = await repository.reveal(
        userId: buyerId,
        listingType: listingType,
        listingId: listingId,
      );
    }
    if (!context.mounted) return;
    final shown = partyDisplayName(
      contact.displayName.isEmpty ? ownerName : contact.displayName,
      l10n,
    );
    final role = listingType == ContactRevealRepository.tripListing
        ? l10n.trucker
        : l10n.farmer;
    await showContactActionsSheet(
      context,
      name: shown.isEmpty ? role : shown,
      roleLabel: role,
      phone: contact.phone,
      onMessage: onMessage,
    );
  } on ContactRevealException catch (e) {
    messenger.showSnackBar(
      SnackBar(
        key: const Key('lite_contact_failure'),
        content: Text(_revealFailureText(l10n, e.failure)),
      ),
    );
  }
}

/// WC-281 (`specs/contracts/lite-mode.md` sections 3 and 4): how a Lite
/// buyer reaches the owner of a crop listing or a trip, straight from the
/// listing: Call and Message.
///
/// Call shows the number already on the device, or asks the server for it
/// (`POST /contact/reveal`); the first reveal on this device shows the
/// disclaimer first. A refusal (daily limit, blocked, listing gone) and a
/// first reveal with no network say so in plain words. Message opens the
/// listing's thread, which the buyer starts.
///
/// Only for a buyer looking at someone else's listing: the screens decide
/// (an owner never sees it on their own listing, and farmers and truckers
/// never see other people's listings at all).
class ListingContactActions extends StatefulWidget {
  /// `crop` or `trip`.
  final String listingType;
  final String listingId;
  final String ownerId;
  final String ownerName;

  /// The signed-in buyer.
  final String buyerId;

  /// The reveal call and its device cache; the app's own when null.
  final ContactRevealRepository? repository;

  const ListingContactActions({
    required this.listingType,
    required this.listingId,
    required this.ownerId,
    required this.ownerName,
    required this.buyerId,
    this.repository,
    super.key,
  });

  @override
  State<ListingContactActions> createState() => _ListingContactActionsState();
}

class _ListingContactActionsState extends State<ListingContactActions> {
  late final ContactRevealRepository _repository =
      widget.repository ?? ContactRevealRepository(api: ApiClient());

  bool _revealing = false;

  bool get _isTrip => widget.listingType == ContactRevealRepository.tripListing;

  Future<void> _call() async {
    if (_revealing) return;
    setState(() => _revealing = true);
    try {
      await revealListingContact(
        context,
        repository: _repository,
        buyerId: widget.buyerId,
        listingType: widget.listingType,
        listingId: widget.listingId,
        ownerName: widget.ownerName,
        onMessage: _message,
      );
    } finally {
      if (mounted) setState(() => _revealing = false);
    }
  }

  void _message() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ConversationScreen(
          contextType: widget.listingType,
          contextId: widget.listingId,
          counterpartId: widget.ownerId,
          counterpartName: partyNameToStore(widget.ownerName),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      key: const Key('lite_listing_contact'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.liteContactListingNote,
          style: const TextStyle(
            fontSize: 13,
            height: 1.4,
            color: AppTheme.slate,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                key: const Key('lite_listing_call'),
                onPressed: _revealing ? null : _call,
                icon: const Icon(Icons.call_outlined),
                label: Text(
                  _isTrip ? l10n.liteCallTrucker : l10n.liteCallFarmer,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('lite_listing_message'),
                onPressed: _message,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                ),
                icon: const Icon(Icons.chat_bubble_outline),
                label: Text(l10n.sendMessage),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
