import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:wereda_connect/features/onboarding/bloc/onboarding_bloc.dart';
import 'package:wereda_connect/features/onboarding/bloc/onboarding_event.dart';
import 'package:wereda_connect/features/onboarding/bloc/onboarding_state.dart';

import '../../../helpers/wait_for.dart';

/// The shared preferences key the bloc stores the welcome flag under.
const _hasSeenWelcomeKey = 'has_seen_welcome';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late OnboardingBloc bloc;
  late List<OnboardingState> states;
  late StreamSubscription<OnboardingState> sub;

  /// Builds a fresh bloc and records every state it emits.
  void build() {
    bloc = OnboardingBloc();
    states = <OnboardingState>[];
    sub = bloc.stream.listen(states.add);
  }

  tearDown(() async {
    await sub.cancel();
    await bloc.close();
  });

  group('OnboardingBloc', () {
    test('AC-1: a new bloc starts in OnboardingInitial', () {
      SharedPreferences.setMockInitialValues({});
      build();

      expect(bloc.state, const OnboardingInitial());
      expect(states, isEmpty);
    });

    test('AC-2: first launch shows the splash', () async {
      SharedPreferences.setMockInitialValues({});
      build();

      bloc.add(const CheckFirstLaunch());
      await waitForStates(states, 1);

      expect(states, [const FirstLaunch()]);
      expect((states.single as FirstLaunch).splashDismissed, isFalse);
    });

    test('AC-3: a returning user skips the welcome flow', () async {
      SharedPreferences.setMockInitialValues({_hasSeenWelcomeKey: true});
      build();

      bloc.add(const CheckFirstLaunch());
      await waitForStates(states, 1);

      expect(states, [const ReturningUser()]);
    });

    test('AC-4: marking the welcome as seen is stored', () async {
      SharedPreferences.setMockInitialValues({});
      build();

      bloc.add(const MarkWelcomeSeen());
      await waitForStates(states, 1);

      expect(states, [const ReturningUser()]);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(_hasSeenWelcomeKey), isTrue);
    });

    test(
        'AC-4: a later launch after marking the welcome seen is a returning '
        'user', () async {
      SharedPreferences.setMockInitialValues({});
      build();

      bloc.add(const MarkWelcomeSeen());
      await waitForStates(states, 1);
      await sub.cancel();
      await bloc.close();

      build();
      bloc.add(const CheckFirstLaunch());
      await waitForStates(states, 1);

      expect(states, [const ReturningUser()]);
    });

    test('AC-5: dismissing the splash shows the welcome screen', () async {
      SharedPreferences.setMockInitialValues({});
      build();

      bloc.add(const CheckFirstLaunch());
      await waitForStates(states, 1);
      expect(states, [const FirstLaunch()]);

      bloc.add(const DismissSplash());
      await waitForStates(states, 2);

      expect(states, [
        const FirstLaunch(),
        const FirstLaunch(splashDismissed: true),
      ]);
      expect((states.last as FirstLaunch).splashDismissed, isTrue);
    });

    test('AC-6: going back to the welcome screen keeps the stored flag',
        () async {
      SharedPreferences.setMockInitialValues({_hasSeenWelcomeKey: true});
      build();

      bloc.add(const ShowWelcomeScreen());
      await waitForStates(states, 1);

      expect(states, [const FirstLaunch(splashDismissed: true)]);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(_hasSeenWelcomeKey), isTrue);
    });

    test(
        'AC-6: going back from login after a returning user check lands on '
        'the welcome screen', () async {
      SharedPreferences.setMockInitialValues({_hasSeenWelcomeKey: true});
      build();

      bloc.add(const CheckFirstLaunch());
      await waitForStates(states, 1);
      bloc.add(const ShowWelcomeScreen());
      await waitForStates(states, 2);

      expect(states, [
        const ReturningUser(),
        const FirstLaunch(splashDismissed: true),
      ]);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(_hasSeenWelcomeKey), isTrue);
    });
  });
}
