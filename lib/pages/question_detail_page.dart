import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../config/api_config.dart';
import '../controllers/auth_controller.dart';
import '../controllers/question_cache_controller.dart';
import '../l10n/app_localizations.dart' show AppLocalizations;
import '../models/answer_option.dart';
import '../models/answer_stats.dart';
import '../models/question.dart';
import '../models/special_category.dart';
import '../services/admin_service.dart';
import '../services/auth_middleware.dart';
import '../services/navigation_service.dart';
import '../services/question_stats_service.dart';
import '../utils/error_handler.dart';
import '../widgets/configuration_menu.dart';
import '../widgets/question_stats_widget.dart';
import '../widgets/snack_bars.dart';
import '../widgets/suggest_answer_dialog.dart';

/// Detail page for a single question.
///
/// Displays the question text, its answer options (which can be voted on),
/// and aggregated voting statistics including gender breakdowns.
class QuestionDetailsPage extends StatefulWidget {
  final Question question;

  /// Called whenever an action on this page changes the answered state of
  /// [question] in a way the backing question list must reflect — i.e. after a
  /// successful answer submission, answer deletion, or an "already answered"
  /// (409) response. The list page uses this to reload immediately so the
  /// updated `answered` flag is shown on return instead of only after a
  /// manual reload.
  final void Function()? onQuestionUpdated;

  const QuestionDetailsPage({
    super.key,
    required this.question,
    this.onQuestionUpdated,
  });

  @override
  State<QuestionDetailsPage> createState() => _QuestionDetailsPageState();
}

class _QuestionDetailsPageState extends State<QuestionDetailsPage> {
  final AuthMiddleware _authMiddleware = AuthMiddleware();
  final AdminService _adminService = AdminService();
  List<AnswerOption> _answers = [];
  String? _errorMessage;
  bool _isLoading = true;
  final Set<int> _submittingAnswerIds = {};
  final Set<int> _votedAnswerIds = {};

  /// Tracks whether the current user has answered this question within this
  /// page's lifetime, seeded from the [Question.answered] snapshot. This is
  /// kept separately because the [Question] passed in is an immutable snapshot
  /// that goes stale the moment the user answers or deletes an answer in this
  /// session — it would otherwise leave the delete-answer button out of sync.
  bool _hasAnswered = false;

  // Statistics controller owning the active segment, lazy fetching and the
  // per-segment cache (see [QuestionStatsController]).
  late final QuestionStatsController _statsController;

  // Delete question state
  bool _isDeleting = false;

  // Change question state
  bool _isChanging = false;

  // Delete answer state
  bool _isDeletingAnswer = false;

  QuestionCacheController? _cacheController;
  int _cacheRevision = 0;

  @override
  void initState() {
    super.initState();
    // Seed the answered tracker from the (possibly stale) snapshot carried by
    // the question. The detail page does not re-fetch the question object, so we
    // keep our own mutable copy that stays accurate as the user acts.
    _hasAnswered = widget.question.answered;
    // Overall statistics need no build context (localization happens inside
    // the stats widget), so loading can start right away. Further segments
    // load lazily when the user selects them.
    _statsController = QuestionStatsController(
      questionId: widget.question.id,
      onUnauthorized: NavigationService.navigateToLogin,
    );
    _statsController.select(StatsQuery());
    // Refresh the statistics tag contract (bucket width, nationalities,
    // newly added tags); failures keep the built-in fallback dimensions.
    unawaited(_statsController.loadMeta());
    _cacheController = Provider.of<QuestionCacheController?>(
      context,
      listen: false,
    );
    _cacheRevision = _cacheController?.revision ?? 0;
    _cacheController?.addListener(_handleCacheInvalidation);
    // Defer other initial fetches until after the first frame is built so the
    // build context can depend on inherited widgets such as `AppLocalizations`.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _fetchAnswers();
    });
    // If the question was already answered (from the authenticated search endpoint),
    // we don't know which specific answer was chosen, but we can show the delete button.
    // The delete endpoint only needs the question ID, not the answer ID.
  }

  @override
  void dispose() {
    _cacheController?.removeListener(_handleCacheInvalidation);
    _statsController.dispose();
    super.dispose();
  }

  void _handleCacheInvalidation() {
    final revision = _cacheController?.revision ?? 0;
    if (revision == _cacheRevision) return;
    _cacheRevision = revision;
    if (!mounted) return;
    unawaited(_fetchAnswers());
    unawaited(_statsController.refresh());
  }

  void _invalidatePublicQuestions() {
    final controller = Provider.of<QuestionCacheController?>(
      context,
      listen: false,
    );
    if (controller == null) return;
    // This detail is about to pop; do not start redundant requests in itself.
    _cacheRevision = controller.revision + 1;
    controller.invalidate();
  }

  /// Deletes the current question (admin only).
  Future<void> _deleteQuestion() async {
    final l10n = AppLocalizations.of(context);
    final authController = context.read<AuthController>();

    if (!authController.canModerateQuestions) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.deleteQuestion),
        content: Text(l10n.deleteQuestionConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(l10n.deleteQuestion),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    setState(() => _isDeleting = true);

    try {
      await _adminService.deleteQuestion(widget.question.id);
      if (!mounted) return;
      _invalidatePublicQuestions();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.deleteQuestionSuccess),
          backgroundColor: Colors.green,
          behavior: SnackBarBehavior.floating,
        ),
      );

      // Navigate back to home page
      if (mounted) {
        Navigator.pop(
          context,
          true,
        ); // Return true to indicate question was deleted
      }
    } on AdminException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 401) {
        context.read<AuthController>().logout(showLoginPage: true);
        return;
      }
      if (e.statusCode == 404) {
        // The question disappeared; invalidate the parent collection immediately.
        _invalidatePublicQuestions();
        Navigator.of(context).pop(true);
        return;
      }
      if (e.statusCode == 403) {
        showErrorSnackBar(context, l10n.notAuthorizedMessage);
        return;
      }
      showErrorSnackBar(context, l10n.deleteQuestionFailed);
    } catch (_) {
      if (!mounted) return;
      showErrorSnackBar(context, l10n.deleteQuestionFailed);
    } finally {
      if (mounted) {
        setState(() => _isDeleting = false);
      }
    }
  }

  /// Changes the current question text (admin only).
  Future<void> _changeQuestionText() async {
    final l10n = AppLocalizations.of(context);
    final authController = context.read<AuthController>();

    if (!authController.canModerateQuestions) return;

    final TextEditingController textController = TextEditingController(
      text: widget.question.text,
    );

    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.changeQuestionTitle),
        content: SizedBox(
          width: 500,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.currentQuestionText,
                style: Theme.of(
                  context,
                ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  widget.question.text,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              const SizedBox(height: 24),
              Text(
                l10n.newQuestionText,
                style: Theme.of(
                  context,
                ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: textController,
                maxLines: 3,
                minLines: 1,
                decoration: InputDecoration(
                  hintText: l10n.newQuestionText,
                  border: const OutlineInputBorder(),
                ),
                autofocus: true,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: _isChanging
                ? null
                : () {
                    if (textController.text.trim().isNotEmpty) {
                      Navigator.pop(context, textController.text.trim());
                    }
                  },
            child: _isChanging
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Theme.of(context).colorScheme.onPrimary,
                    ),
                  )
                : Text(l10n.changeQuestion),
          ),
        ],
      ),
    );

    if (result == null || result.isEmpty || !mounted) return;

    setState(() => _isChanging = true);

    try {
      await _adminService.changeQuestionText(widget.question.id, result);
      if (!mounted) return;
      _invalidatePublicQuestions();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.changeQuestionSuccess),
          backgroundColor: Colors.green,
          behavior: SnackBarBehavior.floating,
        ),
      );

      // Navigate back to home page with updated question
      if (mounted) {
        Navigator.pop(context, true);
      }
    } on AdminException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 401) {
        context.read<AuthController>().logout(showLoginPage: true);
        return;
      }
      if (e.statusCode == 404) {
        // The question disappeared; invalidate the parent collection immediately.
        _invalidatePublicQuestions();
        Navigator.of(context).pop(true);
        return;
      }
      if (e.statusCode == 403) {
        showErrorSnackBar(context, l10n.notAuthorizedMessage);
        return;
      }
      showErrorSnackBar(context, l10n.changeQuestionFailed);
    } catch (_) {
      if (!mounted) return;
      showErrorSnackBar(context, l10n.changeQuestionFailed);
    } finally {
      if (mounted) {
        setState(() => _isChanging = false);
      }
    }
  }

  /// Deletes the user's own answer to the current question.
  Future<void> _deleteAnswer() async {
    final l10n = AppLocalizations.of(context);
    final authController = context.read<AuthController>();

    if (!authController.isAuthenticated) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.deleteAnswer),
        content: Text(l10n.deleteAnswerConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(l10n.deleteAnswer),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    setState(() => _isDeletingAnswer = true);

    try {
      final response = await _authMiddleware.delete(
        '${ApiConfig.baseUrl}/questions/${widget.question.id}/answer',
      );

      if (!mounted) return;

      if (response.statusCode == 200) {
        setState(() {
          _isDeletingAnswer = false;
          _votedAnswerIds.clear();
          _hasAnswered = false;
        });
        // The cached question list still reports the old `answered` flag;
        // reload it so the question is no longer marked as answered on return.
        widget.onQuestionUpdated?.call();
        // Refresh statistics (cached segments are dropped) so the visible
        // segment reflects the removed vote.
        unawaited(_statsController.refresh());
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.deleteAnswerSuccess),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else if (response.statusCode == 401) {
        NavigationService.navigateToLogin();
      } else if (response.statusCode == 404) {
        showErrorSnackBar(context, l10n.deleteAnswerFailed);
      } else {
        showErrorSnackBar(context, l10n.deleteAnswerFailed);
      }
    } catch (e) {
      if (!mounted) return;
      showErrorSnackBar(context, l10n.deleteAnswerFailed);
    } finally {
      if (mounted) {
        setState(() => _isDeletingAnswer = false);
      }
    }
  }

  /// Opens the suggest-answer dialog for the current question.
  ///
  /// Proposing a new answer option requires an authenticated user (the backend
  /// stores the proposal as a `pending` submission owned by the caller), so
  /// guests are asked to sign in first — the same flow the question submission
  /// button uses. The proposal only becomes votable once an administrator
  /// approves it, so nothing on this page changes immediately; [onSubmitted]
  /// simply lets the caller react if it wants to.
  Future<void> _suggestAnswer() async {
    final authController = context.read<AuthController>();
    if (!authController.isAuthenticated) {
      await _promptSignIn(authController);
      return;
    }
    if (!mounted) return;
    await showSuggestAnswerDialog(
      context,
      questionId: widget.question.id,
      questionText: widget.question.text,
    );
  }

  /// Asks a guest to sign in before suggesting an answer. Confirming routes
  /// them to the login page via [AuthController.logout], the app's established
  /// way of making `AuthGate` show the login screen.
  Future<void> _promptSignIn(AuthController authController) async {
    final l10n = AppLocalizations.of(context);
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.signInToSuggestAnswer),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.signIn),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await authController.logout(showLoginPage: true);
  }

  Future<void> _fetchAnswers() async {
    final l10n = AppLocalizations.of(context);
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final response = await _authMiddleware.get(
        '${ApiConfig.baseUrl}/questions/${widget.question.id}/answers',
      );

      if (response.statusCode == 200) {
        final List<dynamic> data =
            (jsonDecode(response.body) as List?) ?? <dynamic>[];
        setState(() {
          _answers = data
              .map((e) => AnswerOption.fromJson(e as Map<String, dynamic>))
              .toList();
          _isLoading = false;
        });
      } else if (response.statusCode == 401) {
        NavigationService.navigateToLogin();
      } else if (response.statusCode == 404) {
        _invalidatePublicQuestions();
        if (mounted) Navigator.of(context).pop(true);
      } else {
        setState(() {
          _errorMessage = l10n.serverError;
          _isLoading = false;
        });
      }
    } catch (e) {
      setState(() {
        _errorMessage = localizedError(l10n, e);
        _isLoading = false;
      });
    }
  }

  /// Asks the user to consent to answering a special-category question.
  ///
  /// Returns true only when the user explicitly confirmed; cancelling or
  /// dismissing the dialog returns false.
  Future<bool> _requestSpecialCategoryConsent() async {
    final l10n = AppLocalizations.of(context);
    final categoryLabel = switch (widget.question.specialCategory) {
      SpecialCategory.racialOrEthnicOrigin =>
        l10n.specialCategoryRacialOrEthnicOrigin,
      SpecialCategory.politicalOpinion => l10n.specialCategoryPoliticalOpinion,
      SpecialCategory.religiousOrPhilosophicalBelief =>
        l10n.specialCategoryReligiousOrPhilosophicalBelief,
      SpecialCategory.tradeUnionMembership =>
        l10n.specialCategoryTradeUnionMembership,
      SpecialCategory.geneticData => l10n.specialCategoryGeneticData,
      SpecialCategory.biometricData => l10n.specialCategoryBiometricData,
      SpecialCategory.health => l10n.specialCategoryHealth,
      SpecialCategory.sexLifeOrOrientation =>
        l10n.specialCategorySexLifeOrOrientation,
      SpecialCategory.criminalConvictions =>
        l10n.specialCategoryCriminalConvictions,
      SpecialCategory.none => '',
    };

    final consent = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.specialCategoryConsentTitle),
        content: Text(l10n.specialCategoryConsentBody(categoryLabel)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(l10n.specialCategoryConsentAccept),
          ),
        ],
      ),
    );
    return consent ?? false;
  }

  Future<void> _submitAnswer(AnswerOption answer) async {
    final l10n = AppLocalizations.of(context);

    // Questions flagged with a special category may only be answered after
    // explicit consent, which is sent along with the answer.
    final bool needsConsent =
        widget.question.specialCategory != SpecialCategory.none;
    if (needsConsent) {
      final consented = await _requestSpecialCategoryConsent();
      if (!consented || !mounted) return;
    }

    setState(() {
      _submittingAnswerIds.add(answer.id);
    });

    try {
      // Tags are derived by the backend from the user profile.
      final body = jsonEncode({
        'answer_id': answer.id,
        if (needsConsent) 'special_category_consent': true,
      });

      final response = await _authMiddleware.post(
        '${ApiConfig.baseUrl}/questions/${widget.question.id}/answer',
        body: body,
      );

      if (!mounted) return;

      if (response.statusCode == 200 || response.statusCode == 201) {
        setState(() {
          _submittingAnswerIds.remove(answer.id);
          _votedAnswerIds.add(answer.id);
          _hasAnswered = true;
        });
        // Ask the question list to reload so the answered flag (and any active
        // "unanswered only" filter) is correct on return instead of only after
        // a manual reload.
        widget.onQuestionUpdated?.call();
        // Refresh statistics (cached segments are dropped) so the visible
        // segment reflects the new vote.
        unawaited(_statsController.refresh());
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.voteSubmitted(answer.text)),
            backgroundColor: Theme.of(context).colorScheme.primaryContainer,
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else if (response.statusCode == 409) {
        // The backend enforces "one answer per user" and returns 409 when the
        // question has already been answered. The clicked option must NOT be
        // highlighted as voted: the vote was not recorded and the chosen
        // option may not even be the one previously submitted. Just clear the
        // submitting state and inform the user.
        setState(() {
          _submittingAnswerIds.remove(answer.id);
          // The question is answered (the cached list just hasn't caught up
          // yet), so offer the delete-answer button and reload the list.
          _hasAnswered = true;
        });
        widget.onQuestionUpdated?.call();
        showErrorSnackBar(context, l10n.alreadyAnswered);
      } else if (response.statusCode == 401) {
        NavigationService.navigateToLogin();
      } else {
        setState(() {
          _submittingAnswerIds.remove(answer.id);
        });
        showErrorSnackBar(context, l10n.voteSubmitFailed(l10n.serverError));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submittingAnswerIds.remove(answer.id);
      });
      showErrorSnackBar(
        context,
        l10n.voteSubmitFailed(localizedError(l10n, e)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final authController = context.watch<AuthController>();

    return Scaffold(
      appBar: AppBar(
        backgroundColor: colorScheme.surface,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(l10n.questionDetailsTitle),
        actions: [
          if (authController.canModerateQuestions) ...[
            IconButton(
              onPressed: _isDeleting ? null : _deleteQuestion,
              icon: _isDeleting
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colorScheme.onSurface,
                      ),
                    )
                  : const Icon(Icons.delete_outline),
              tooltip: l10n.deleteQuestion,
            ),
            IconButton(
              onPressed: _isChanging ? null : _changeQuestionText,
              icon: _isChanging
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colorScheme.onSurface,
                      ),
                    )
                  : const Icon(Icons.edit_outlined),
              tooltip: l10n.changeQuestion,
            ),
          ],
          const ConfigurationMenu(),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Question card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.help_outline,
                        color: colorScheme.primary,
                        size: 28,
                      ),
                      const SizedBox(width: 12),
                      Text(
                        l10n.questionLabel,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Hero(
                    tag: 'question_text_${widget.question.id}',
                    child: Text(
                      widget.question.text,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w600, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Answers section
            Row(
              children: [
                Text(
                  l10n.possibleAnswers,
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                ),
                // Show delete button if the user has already answered. We use
                // [_hasAnswered] (a mutable tracker) instead of the immutable
                // [Question.answered] snapshot so the button stays in sync after
                // the user answers or deletes their answer in this session.
                if (_hasAnswered || _votedAnswerIds.isNotEmpty) ...[
                  const Spacer(),
                  if (!_isDeletingAnswer)
                    TextButton.icon(
                      onPressed: _deleteAnswer,
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: Text(l10n.deleteAnswer),
                      style: TextButton.styleFrom(
                        foregroundColor: colorScheme.error,
                      ),
                    )
                  else
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colorScheme.error,
                      ),
                    ),
                ],
              ],
            ),
            const SizedBox(height: 12),

            if (_isLoading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (_errorMessage != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.error_outline,
                      color: colorScheme.onErrorContainer,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: TextStyle(color: colorScheme.onErrorContainer),
                      ),
                    ),
                  ],
                ),
              )
            else if (_answers.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.3,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  l10n.noAnswersAvailable,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              )
            else
              ..._answers.map((answer) {
                final isSubmitting = _submittingAnswerIds.contains(answer.id);
                final isVoted = _votedAnswerIds.contains(answer.id);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Card(
                    elevation: 1,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: InkWell(
                      onTap: isSubmitting || isVoted
                          ? null
                          : () => _submitAnswer(answer),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          color: isVoted
                              ? colorScheme.primaryContainer.withValues(
                                  alpha: 0.4,
                                )
                              : colorScheme.surface,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: isVoted
                                    ? colorScheme.primary
                                    : colorScheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: isSubmitting
                                  ? SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: colorScheme.onSecondaryContainer,
                                      ),
                                    )
                                  : Icon(
                                      isVoted
                                          ? Icons.check_circle
                                          : Icons.check_circle_outline,
                                      color: isVoted
                                          ? colorScheme.onPrimary
                                          : colorScheme.onSecondaryContainer,
                                      size: 20,
                                    ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(
                                answer.text,
                                style: Theme.of(context).textTheme.bodyLarge
                                    ?.copyWith(fontWeight: FontWeight.w500),
                              ),
                            ),
                            Icon(
                              isVoted
                                  ? Icons.how_to_vote
                                  : Icons.how_to_vote_outlined,
                              color: isVoted
                                  ? colorScheme.primary
                                  : colorScheme.onSurfaceVariant,
                              size: 20,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }),

            // Suggest a new answer option for this question. The proposal
            // enters the admin review queue as `pending` and only becomes
            // votable once an administrator approves it, so the button is
            // available regardless of the answers state above.
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _suggestAnswer,
                icon: const Icon(Icons.add_comment_outlined, size: 18),
                label: Text(l10n.suggestAnswer),
              ),
            ),

            const SizedBox(height: 32),

            // Statistics section
            Row(
              children: [
                Icon(
                  Icons.bar_chart_rounded,
                  color: colorScheme.primary,
                  size: 24,
                ),
                const SizedBox(width: 8),
                Text(
                  l10n.statistics,
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
              color: colorScheme.surface,
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: QuestionStatsWidget(controller: _statsController),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
