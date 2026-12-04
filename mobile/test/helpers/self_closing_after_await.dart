import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/models/user.dart';
import 'package:wereda_connect/core/sync/listing_report_rules.dart';
import 'package:wereda_connect/features/listing_report/domain/base_listing_report_repository.dart';
import 'package:wereda_connect/features/listing_report/presentation/report_listing_sheet.dart';
import 'package:wereda_connect/features/reputation/domain/models/reputation_event.dart';
import 'package:wereda_connect/features/reputation/presentation/widgets/appeal_dialog.dart';

import '../features/reputation/reputation_fixtures.dart';

/// Answers a report when the test says so.
class _HeldReportRepository extends BaseListingReportRepository {
  final answer = Completer<ListingReportOutcome>();

  @override
  Future<ListingReportOutcome> report({
    required String reporterId,
    required ReportedListingType listingType,
    required String listingId,
    required ListingReportReason reason,
  }) =>
      answer.future;
}

/// FUP-624: a sheet or dialog of [role] that closes itself after an await,
/// for the shells' role change tests. A buyer reports a listing (the report
/// sheet, a bottom sheet on the navigator of the page that opens it); a
/// farmer or a trucker appeals a penalty (the appeal dialog, on the root
/// navigator). Each waits for its answer until [answer].
class SelfClosingAfterAwait {
  SelfClosingAfterAwait(this.role) {
    when(() => _reputation.readAppealDraft(any(), any()))
        .thenAnswer((_) async => null);
    when(() => _reputation.saveAppealDraft(any(), any(), any()))
        .thenAnswer((_) async {});
    when(
      () => _reputation.submitAppeal(
        userId: any(named: 'userId'),
        eventId: any(named: 'eventId'),
        text: any(named: 'text'),
        photo: any(named: 'photo'),
        photoContentType: any(named: 'photoContentType'),
      ),
    ).thenAnswer((_) => _appeal.future);
  }

  final UserRole role;
  final _reports = _HeldReportRepository();
  final _reputation = MockReputationRepository();
  final _appeal = Completer<ReputationAppeal>();

  bool get _isBuyer => role == UserRole.buyer;

  /// The button that opens it, labelled [label].
  Widget opener(String label) =>
      RepositoryProvider<BaseListingReportRepository>.value(
        value: _reports,
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => _isBuyer
                ? showReportListingSheet(
                    context,
                    listingType: ReportedListingType.crop,
                    listingId: 'crop-1',
                    reporterId: 'u-1',
                  )
                : showAppealDialog(
                    context,
                    repository: _reputation,
                    userId: 'u-1',
                    event: reputationEvent('CANCEL#ord-1', canAppeal: true),
                    pickPhoto: () async => null,
                  ),
            child: Text(label),
          ),
        ),
      );

  /// It, while it is open.
  Finder get shown => _isBuyer
      ? find.byType(ReportListingSheet)
      : find.byKey(const Key('reputation_appeal_dialog'));

  /// Opens it from [label] and sends; the answer is held.
  Future<void> openAndSend(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
    expect(shown, findsOneWidget);
    if (_isBuyer) {
      await tester.tap(find.byKey(const Key('report_reason_scam')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('report_listing_send')));
    } else {
      await tester.enterText(
        find.byKey(const Key('reputation_appeal_text')),
        'The road was closed by the flood.',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('reputation_appeal_send')));
    }
    await tester.pump();
  }

  /// Lets the held answer through: it then closes itself.
  void answer() => _isBuyer
      ? _reports.answer.complete(ListingReportOutcome.accepted)
      : _appeal.complete(ReputationAppeal.sent);
}
