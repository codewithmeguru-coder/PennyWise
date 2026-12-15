import 'package:flutter/material.dart';

import '../accounts/account_repository.dart';
import '../accounts/anchor_log.dart';
import '../categorization/category_registry.dart';
import '../categorization/category_rule_repository.dart';
import '../data/avatar_repository.dart';
import '../data/budget_repository.dart';
import '../data/category_budget_repository.dart';
import '../data/category_repository.dart';
import '../data/transaction_repository.dart';
import '../data/transaction_store.dart';
import '../services/auth_service.dart';
import '../services/account_deletion.dart';
import '../security/app_lock_gate.dart';
import '../services/avatar_store.dart';
import '../services/photo_picker.dart';
import '../maintenance/internal_transfer_fix.dart';
import '../runway/runway_controller.dart';
import '../runway/runway_reminders.dart';
import '../runway/runway_repository.dart';
import '../maintenance/sim_backfill.dart';
import '../maintenance/ziidi_fix.dart';
import '../sms/fuliza_import.dart';
import '../sms/sms_gateway.dart';
import '../services/exchange_rates.dart';
import '../sms/sms_import_service.dart';
import '../sms/sms_settings.dart';
import '../theme/app_theme.dart';
import 'auth/login_screen.dart';
import 'home_shell.dart';

/// Shows the login flow or the main app depending on the auth state.
///
/// Signing in, registering and signing out never navigate by hand; they
/// change the auth state and this widget rebuilds.
class AuthGate extends StatefulWidget {
  const AuthGate({
    super.key,
    required this.authService,
    required this.repositoryForUser,
    required this.budgetRepositoryForUser,
    required this.categoryBudgetsForUser,
    required this.categoriesForUser,
    required this.avatarForUser,
    required this.photoPicker,
    required this.categoryRulesForUser,
    required this.accountsForUser,
    required this.smsGateway,
    required this.smsSettingsForUser,
    required this.runwayForUser,
    required this.runwayRemindersForUser,
  });

  final AuthService authService;
  final TransactionRepository Function(String uid) repositoryForUser;
  final BudgetRepository Function(String uid) budgetRepositoryForUser;
  final CategoryBudgetRepository Function(String uid) categoryBudgetsForUser;
  final CategoryRepository Function(String uid) categoriesForUser;
  final AvatarRepository Function(String uid) avatarForUser;
  final PhotoPicker photoPicker;
  final CategoryRuleRepository Function(String uid) categoryRulesForUser;
  final AccountRepository Function(String uid) accountsForUser;
  final SmsGateway smsGateway;
  final SmsSettings Function(String uid) smsSettingsForUser;
  final RunwayRepository Function(String uid) runwayForUser;
  final RunwayReminders Function(String uid) runwayRemindersForUser;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  // Subscribed once. Passing a new stream on every build would make the
  // StreamBuilder resubscribe, flash the loading screen, and throw away the
  // signed-in user's state.
  late final Stream<AppUser?> _userChanges = widget.authService.userChanges;

  @override
  Widget build(BuildContext context) {
    final authService = widget.authService;
    return StreamBuilder<AppUser?>(
      stream: _userChanges,
      builder: (context, snapshot) {
        // Firebase restores a saved session asynchronously on start-up.
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const _AuthLoadingScreen();
        }

        final user = snapshot.data;
        if (user == null) return LoginScreen(authService: authService);

        return _SignedInScope(
          // A different user gets a fresh store (and fresh tab state).
          key: ValueKey(user.uid),
          user: user,
          repository: widget.repositoryForUser(user.uid),
          budgetRepository: widget.budgetRepositoryForUser(user.uid),
          categoryBudgets: widget.categoryBudgetsForUser(user.uid),
          categories: widget.categoriesForUser(user.uid),
          avatar: widget.avatarForUser(user.uid),
          photoPicker: widget.photoPicker,
          categoryRules: widget.categoryRulesForUser(user.uid),
          accounts: widget.accountsForUser(user.uid),
          smsGateway: widget.smsGateway,
          smsSettings: widget.smsSettingsForUser(user.uid),
          runway: widget.runwayForUser(user.uid),
          runwayReminders: widget.runwayRemindersForUser(user.uid),
          onSignOut: authService.signOut,
          auth: authService,
        );
      },
    );
  }
}

/// Owns the signed-in user's [TransactionStore] and [SmsImportService] for
/// as long as they stay signed in, and closes both on sign-out (so detected
/// transactions always go to the account that is signed in right now).
class _SignedInScope extends StatefulWidget {
  const _SignedInScope({
    super.key,
    required this.user,
    required this.repository,
    required this.budgetRepository,
    required this.categoryBudgets,
    required this.categories,
    required this.avatar,
    required this.photoPicker,
    required this.categoryRules,
    required this.accounts,
    required this.smsGateway,
    required this.smsSettings,
    required this.runway,
    required this.runwayReminders,
    required this.onSignOut,
    required this.auth,
  });

  final AppUser user;
  final TransactionRepository repository;
  final BudgetRepository budgetRepository;
  final CategoryBudgetRepository categoryBudgets;
  final CategoryRepository categories;
  final AvatarRepository avatar;
  final PhotoPicker photoPicker;
  final CategoryRuleRepository categoryRules;
  final AccountRepository accounts;
  final SmsGateway smsGateway;
  final SmsSettings smsSettings;
  final RunwayRepository runway;
  final RunwayReminders runwayReminders;
  final Future<void> Function() onSignOut;

  /// For Settings › Delete account (confirming it's the owner first).
  final AuthService auth;

  @override
  State<_SignedInScope> createState() => _SignedInScopeState();
}

class _SignedInScopeState extends State<_SignedInScope>
    with WidgetsBindingObserver {
  late final TransactionStore _store = TransactionStore(widget.repository);
  late final CategoryRuleStore _rules =
      CategoryRuleStore(widget.categoryRules);
  late final AccountStore _accounts = AccountStore(widget.accounts);

  /// This user's own profile photo, while signed in.
  late final AvatarStore _avatar = AvatarStore(widget.avatar);

  /// This user's own categories, for every lookup while signed in.
  late final CategoryRegistry _categories =
      CategoryRegistry(widget.categories);
  late final SmsImportService _sms = SmsImportService(
    gateway: widget.smsGateway,
    settings: widget.smsSettings,
    // Detected transactions go through the same store and repository as
    // manual ones, into users/{uid}/transactions.
    save: (t, key) => _store.addDetected(t, dedupeKey: key),
    // The user's learned categories are used first for new imports.
    rules: () => _rules.rules,
    // Each SMS goes to the account of the SIM that received it.
    accounts: () => _accounts,
    // A top-up into Equity whose M-Pesa side is already saved isn't
    // added a second time.
    isSaved: (id) => _store.transactions.any((t) => t.id == id),
    // ...its M-Pesa side becomes a move into Equity instead.
    convert: _store.convertDetected,
    // USD card payments: that day's market rate, marked as estimated.
    rates: OnlineExchangeRates(),
  );
  late final AnchorKeeper _anchors = AnchorKeeper(_accounts);

  /// "Make it last": the plan, its daily amount and its reminders.
  late final RunwayController _runway = RunwayController(
    repository: widget.runway,
    store: _store,
    reminders: widget.runwayReminders,
  );
  late final ZiidiFixer _ziidi = ZiidiFixer(
    repository: FirestoreZiidiFixRepository(uid: widget.user.uid),
    store: SharedPrefsZiidiFixStore(uid: widget.user.uid),
    gateway: widget.smsGateway,
    accounts: () => _accounts,
  );
  late final SimBackfill _simBackfill = SimBackfill(
    repo: FirestoreSimBackfillRepository(uid: widget.user.uid),
    store: SharedPrefsZiidiFixStore.prefixed(
        'sim_backfill_${widget.user.uid}_'),
    gateway: widget.smsGateway,
    accounts: () => _accounts,
    transactions: () => _store.transactions,
  );
  /// Settings › Delete account: this user's records, this phone's
  /// settings for them (and App Lock), then their sign-in.
  late final AccountDeletion _deletion = AccountDeletion(
    data: FirestoreUserDataStore(uid: widget.user.uid),
    auth: widget.auth,
    clearLocal: () async {
      final lock = context
          .getInheritedWidgetOfExactType<AppLockScope>()
          ?.notifier;
      await LocalUserData.clear(widget.user.uid);
      await lock?.resetAfterSignOut();
    },
  );

  late final MoveFix _moveFix = MoveFix(
    repository: FirestoreMoveFixRepository(uid: widget.user.uid),
    store: SharedPrefsMoveFixStore(uid: widget.user.uid),
    gateway: widget.smsGateway,
    accounts: () => _accounts,
    transactions: () => _store.transactions,
  );
  late final FulizaImporter _fuliza = FulizaImporter(
    gateway: widget.smsGateway,
    settings: widget.smsSettings,
    accounts: () => _accounts,
    existingIds: () => {for (final t in _store.transactions) t.id},
    save: (t, key) => _store.addDetected(t, dedupeKey: key),
    delete: _store.delete,
  );
  NavigatorState? _navigator;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _categories; // start loading the user's categories straight away
    _startDetectionOnceAccountsLoad();
  }

  /// SMS detection (which does nothing unless the user turned it on) starts
  /// only once the accounts have loaded, so a message read at sign-in gets
  /// its SIM's account instead of being saved with none. Failing to load
  /// counts as loaded, so detection still runs.
  void _startDetectionOnceAccountsLoad() {
    if (_accounts.isLoaded) {
      _sms.start();
      return;
    }
    void loaded() {
      if (!_accounts.isLoaded) return;
      _accounts.removeListener(loaded);
      if (mounted) _sms.start();
    }

    _accounts.addListener(loaded);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Catch up on SMS that arrived while the app was in the background.
    if (state == AppLifecycleState.resumed) _sms.onAppResumed();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Kept for dispose(), where looking it up via context isn't allowed.
    _navigator = Navigator.of(context);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sms.dispose();
    _rules.dispose();
    _categories.dispose(); // clears them, so the next user never sees them
    _avatar.dispose(); // the next user never sees this photo
    _accounts.dispose();
    _runway.dispose(); // also removes this user's reminders
    _store.dispose();
    // The session ended (sign-out, or the account was disabled elsewhere).
    // Close any form or dialog still open on top of the home screen so it
    // doesn't sit over the login screen with the old user's data.
    final navigator = _navigator;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (navigator != null && navigator.mounted) {
        navigator.popUntil((route) => route.isFirst);
      }
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return HomeShell(
      store: _store,
      budgetRepository: widget.budgetRepository,
      categoryBudgets: widget.categoryBudgets,
      categories: _categories,
      avatar: _avatar,
      photoPicker: widget.photoPicker,
      categoryRules: _rules,
      accounts: _accounts,
      smsService: _sms,
      fulizaImporter: _fuliza,
      ziidiFixer: _ziidi,
      moveFix: _moveFix,
      simBackfill: _simBackfill,
      anchorKeeper: _anchors,
      user: widget.user,
      onSignOut: widget.onSignOut,
      accountDeletion: _deletion,
      runway: _runway,
    );
  }
}

class _AuthLoadingScreen extends StatelessWidget {
  const _AuthLoadingScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: CircularProgressIndicator(color: context.colors.primary),
      ),
    );
  }
}
