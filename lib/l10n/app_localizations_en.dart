// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appName => 'Vote4It';

  @override
  String welcomeToApp(String appName) {
    return 'Welcome to $appName';
  }

  @override
  String joinApp(String appName) {
    return 'Join $appName';
  }

  @override
  String get signInToContinue => 'Sign in to continue';

  @override
  String get noAccountPrompt => 'Don\'t have an account? ';

  @override
  String get signUp => 'Sign Up';

  @override
  String get signIn => 'Sign In';

  @override
  String get forgotPassword => 'Forgot Password?';

  @override
  String get forgotPasswordTitle => 'Reset Your Password';

  @override
  String get forgotPasswordPrompt =>
      'Enter your email address and we\'ll send you a link to reset your password.';

  @override
  String get forgotPasswordInfo =>
      'If an account with that email exists, a password reset link has been sent.';

  @override
  String get sendResetLink => 'Send Reset Link';

  @override
  String get backToLogin => 'Back to Login';

  @override
  String get resetPasswordTitle => 'Set New Password';

  @override
  String get resetPasswordPrompt =>
      'Enter a new password below. Your password must be at least 8 characters.';

  @override
  String get resetPasswordSuccess =>
      'Your password has been reset. You can now sign in with your new password.';

  @override
  String get resetPasswordTokenMissing =>
      'No reset token was found in the link. Please request a new password reset link.';

  @override
  String get resetPasswordTokenInvalid =>
      'This password reset link is invalid, expired, or has already been used. Please request a new one.';

  @override
  String get passwordMinLengthReset => 'Password must be at least 8 characters';

  @override
  String get confirmNewPasswordLabel => 'Confirm New Password';

  @override
  String get passwordsDoNotMatchReset => 'Passwords do not match';

  @override
  String forgotPasswordFailed(String error) {
    return 'Failed to send reset link: $error';
  }

  @override
  String passwordResetFailed(String error) {
    return 'Password reset failed: $error';
  }

  @override
  String get passwordResetTokenExpired =>
      'This password reset link has expired. Please request a new one.';

  @override
  String get usernameLabel => 'Username';

  @override
  String get passwordLabel => 'Password';

  @override
  String get usernameRequired => 'Please enter your username';

  @override
  String get passwordRequired => 'Please enter your password';

  @override
  String get createAccount => 'Create Account';

  @override
  String get createAccountSubtitle => 'Create an account to get started';

  @override
  String get usernameRequiredAlt => 'Please enter a username';

  @override
  String get usernameMinLength => 'Username must be at least 3 characters';

  @override
  String get emailLabel => 'Email';

  @override
  String get emailRequired => 'Please enter your email';

  @override
  String get emailInvalid => 'Please enter a valid email';

  @override
  String get birthYearLabel => 'Birth Year';

  @override
  String get genderLabel => 'Gender';

  @override
  String get genderMale => 'Male';

  @override
  String get genderFemale => 'Female';

  @override
  String get genderDiverse => 'Diverse';

  @override
  String get nationalityLabel => 'Nationality';

  @override
  String get nationalityOtherLabel => 'Please specify';

  @override
  String get regionLabel => 'Region';

  @override
  String get loadingLabel => 'Loading...';

  @override
  String get selectNationalityFirst => 'Select a nationality first';

  @override
  String get noRegionsAvailable => 'No regions available for this nationality';

  @override
  String get passwordRequiredAlt => 'Please enter a password';

  @override
  String get passwordMinLength => 'Password must be at least 6 characters';

  @override
  String get confirmPasswordLabel => 'Confirm Password';

  @override
  String get confirmPasswordRequired => 'Please confirm your password';

  @override
  String get passwordsDoNotMatch => 'Passwords do not match';

  @override
  String get registrationSuccess => 'Registration successful! Please sign in.';

  @override
  String get haveAccountPrompt => 'Already have an account? ';

  @override
  String get filterDialogTitle => 'Filter by Category';

  @override
  String get noCategoriesAvailable => 'No categories available';

  @override
  String get clear => 'Clear';

  @override
  String get cancel => 'Cancel';

  @override
  String get apply => 'Apply';

  @override
  String get searchDialogTitle => 'Search Questions';

  @override
  String get searchHint => 'Enter search term...';

  @override
  String get ok => 'OK';

  @override
  String get searchFieldHint => 'Search questions...';

  @override
  String get searchTooltip => 'Search questions';

  @override
  String get filterTooltip => 'Filter by category';

  @override
  String get reload => 'Reload';

  @override
  String searchResultsFor(String query) {
    return 'Search results for \"$query\"';
  }

  @override
  String get searchMinChars => 'Type at least three characters';

  @override
  String categoryFallback(int id) {
    return 'Category $id';
  }

  @override
  String get allQuestionsLoaded => 'All questions loaded';

  @override
  String get noQuestionsFound => 'No questions found';

  @override
  String get retry => 'Retry';

  @override
  String get serverError => 'Server returned an error';

  @override
  String get noInternetConnection => 'No internet connection';

  @override
  String get connectionTimeout => 'Connection timed out';

  @override
  String get connectionFailedGeneric => 'Connection failed';

  @override
  String get unknownError => 'Something went wrong. Please try again.';

  @override
  String get questionDetailsTitle => 'Question Details';

  @override
  String get questionLabel => 'Question';

  @override
  String get possibleAnswers => 'Possible Answers';

  @override
  String get noAnswersAvailable => 'No answers available for this question.';

  @override
  String get statistics => 'Statistics';

  @override
  String get questionNotFound => 'Question not found';

  @override
  String get statsNotAvailable => 'Statistics not available';

  @override
  String get statsInsufficientData =>
      'Not enough responses yet to show statistics';

  @override
  String get specialCategoryConsentTitle => 'Sensitive question';

  @override
  String specialCategoryConsentBody(String category) {
    return 'This question deals with the sensitive category \"$category\". Your explicit consent is required to answer it; it will be recorded anonymously together with your answer.';
  }

  @override
  String get specialCategoryConsentAccept => 'I consent and want to answer';

  @override
  String get specialCategoryRacialOrEthnicOrigin => 'Racial or ethnic origin';

  @override
  String get specialCategoryPoliticalOpinion => 'Political opinion';

  @override
  String get specialCategoryReligiousOrPhilosophicalBelief =>
      'Religious or philosophical belief';

  @override
  String get specialCategoryTradeUnionMembership => 'Trade union membership';

  @override
  String get specialCategoryGeneticData => 'Genetic data';

  @override
  String get specialCategoryBiometricData => 'Biometric data';

  @override
  String get specialCategoryHealth => 'Health';

  @override
  String get specialCategorySexLifeOrOrientation =>
      'Sex life or sexual orientation';

  @override
  String get specialCategoryCriminalConvictions => 'Criminal convictions';

  @override
  String get approvalSettingsTitle => 'Approval settings';

  @override
  String get approvalRequirementsHint =>
      'A category and at least two answer options are required to approve.';

  @override
  String get answerOptionsRequired => 'Answer options to complete the question';

  @override
  String answerOptionsNeedMore(int count) {
    return 'An approved question needs at least two answer options, so add $count more.';
  }

  @override
  String get answersAlreadyProvided =>
      'The submitter already provided enough answer options.';

  @override
  String get approvalMinAgeLabel => 'Minimum age';

  @override
  String get specialCategoryLabel => 'Special category';

  @override
  String get specialCategoryNone => 'No special category';

  @override
  String get statsLoadFailed => 'Failed to load statistics';

  @override
  String voteSubmitted(String answer) {
    return 'Vote for \"$answer\" submitted!';
  }

  @override
  String voteSubmitFailed(String error) {
    return 'Failed to submit vote: $error';
  }

  @override
  String get alreadyAnswered => 'You have already answered this question';

  @override
  String get deleteAnswer => 'Delete Answer';

  @override
  String get deleteAnswerConfirm =>
      'Are you sure you want to delete your answer? This action cannot be undone.';

  @override
  String get deleteAnswerSuccess => 'Answer deleted successfully';

  @override
  String get deleteAnswerFailed => 'Failed to delete the answer';

  @override
  String get answered => 'Answered';

  @override
  String get unanswered => 'Unanswered';

  @override
  String get unansweredOnly => 'Unanswered only';

  @override
  String get unansweredOnlyTooltip => 'Show only unanswered questions';

  @override
  String get votesNoun => 'votes';

  @override
  String get noVotesYet => 'No votes yet';

  @override
  String totalVotes(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count votes total',
      one: '$count vote total',
      zero: 'No votes',
    );
    return '$_temp0';
  }

  @override
  String votesCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count votes',
      one: '$count vote',
      zero: 'No votes',
    );
    return '$_temp0';
  }

  @override
  String get viewBars => 'Bars';

  @override
  String get viewDonut => 'Donut';

  @override
  String get breakdownLabel => 'Breakdown';

  @override
  String get filterEveryone => 'Everyone';

  @override
  String get addFilter => 'Add filter';

  @override
  String get statsFilterSheetTitle => 'Break down the results';

  @override
  String get statsFilterSheetHint =>
      'Combine any number of characteristics. Segments with too few responses stay hidden.';

  @override
  String get removeFilterTooltip => 'Remove filter';

  @override
  String get dimensionAge => 'Age';

  @override
  String get dimensionNationality => 'Nationality';

  @override
  String get dimensionRegion => 'Region';

  @override
  String get ageUnder18 => 'Under 18';

  @override
  String get age18To29 => '18–29';

  @override
  String get age30To39 => '30–39';

  @override
  String get age40To49 => '40–49';

  @override
  String get age50To59 => '50–59';

  @override
  String get age60Plus => '60 or older';

  @override
  String get nationalityGermany => 'Germany';

  @override
  String get nationalityAustria => 'Austria';

  @override
  String get nationalitySwitzerland => 'Switzerland';

  @override
  String get nationalityFrance => 'France';

  @override
  String get nationalityItaly => 'Italy';

  @override
  String get nationalityNetherlands => 'Netherlands';

  @override
  String get nationalityPoland => 'Poland';

  @override
  String get nationalitySpain => 'Spain';

  @override
  String get nationalityTurkey => 'Türkiye';

  @override
  String get nationalityUkraine => 'Ukraine';

  @override
  String get uncategorized => 'Uncategorized';

  @override
  String get userInitialFallback => 'U';

  @override
  String get userMenuName => 'User';

  @override
  String get logout => 'Logout';

  @override
  String loginFailed(String error) {
    return 'Login failed: $error';
  }

  @override
  String registrationFailed(String error) {
    return 'Registration failed: $error';
  }

  @override
  String requestFailedStatus(String status) {
    return 'Request failed with status $status';
  }

  @override
  String get login => 'Login';

  @override
  String get changeUser => 'Change User';

  @override
  String get changeUserConfirm =>
      'Do you want to switch to a different user account?';

  @override
  String get no => 'No';

  @override
  String get deleteAccount => 'Delete Account';

  @override
  String get deleteAccountConfirm =>
      'Are you sure you want to delete your account? This action cannot be undone.';

  @override
  String get deleteAccountCancel => 'Cancel';

  @override
  String get deleteAccountPositive => 'Delete';

  @override
  String get userDetails => 'My Details';

  @override
  String get userDetailsTitle => 'Account Details';

  @override
  String get close => 'Close';

  @override
  String get notAvailable => 'Not available';

  @override
  String get edit => 'Edit';

  @override
  String get save => 'Save';

  @override
  String get editUserDetailsTitle => 'Edit Account Details';

  @override
  String get newPasswordLabel => 'New Password';

  @override
  String get newPasswordConfirmLabel => 'Confirm New Password';

  @override
  String get passwordChangeMinLength =>
      'Password must be at least 8 characters';

  @override
  String get profileUpdateSuccess => 'Profile updated successfully';

  @override
  String profileUpdateFailed(String error) {
    return 'Failed to update profile: $error';
  }

  @override
  String deleteAccountFailed(String error) {
    return 'Failed to delete account: $error';
  }

  @override
  String get roleLabel => 'Role';

  @override
  String get userRoleUser => 'User';

  @override
  String get userRoleQuestionAdmin => 'Question admin';

  @override
  String get userRoleSuperAdmin => 'Super admin';

  @override
  String get userRoleUnknown => 'Unknown';

  @override
  String get notAuthorizedTitle => 'Not authorized';

  @override
  String get notAuthorizedMessage =>
      'Your current role does not allow access to this area.';

  @override
  String get backToQuestions => 'Back to questions';

  @override
  String get refreshSession => 'Refresh session';

  @override
  String get accountLockedTitle => 'Account locked';

  @override
  String get accountLockedMessage =>
      'Your account has been locked. Please contact support to restore access.';

  @override
  String get goToLogin => 'Go to login';

  @override
  String get yes => 'Yes';

  @override
  String get questions => 'Questions';

  @override
  String get mySubmissions => 'My Submissions';

  @override
  String get mySubmissionsEmpty => 'You haven\'t submitted any questions yet.';

  @override
  String get createQuestion => 'New Question';

  @override
  String get signInToSubmitQuestion => 'Sign in to submit a question';

  @override
  String get newQuestionTitle => 'Submit a Question';

  @override
  String get questionTextLabel => 'Question';

  @override
  String get questionTextHint => 'Enter your question...';

  @override
  String get categoryLabel => 'Category';

  @override
  String get categoryOptionalLabel => 'Category (optional)';

  @override
  String get noCategory => 'No category';

  @override
  String get selectCategory => 'Select a category';

  @override
  String get languageLabel => 'Language';

  @override
  String get minAgeLabel => 'Minimum age (optional)';

  @override
  String get minAgeHint => '0 = everyone';

  @override
  String get submit => 'Submit';

  @override
  String get submissionCreated => 'Question submitted for review';

  @override
  String get submissionFailed => 'Failed to submit the question';

  @override
  String get submissionLoadFailed => 'Failed to load your submissions';

  @override
  String get submissionPending => 'Pending';

  @override
  String get submissionApproved => 'Approved';

  @override
  String get submissionRejected => 'Rejected';

  @override
  String get requiredField => 'This field is required';

  @override
  String submittedOn(String date) {
    return 'Submitted on $date';
  }

  @override
  String get answerOptionsLabel => 'Answer options';

  @override
  String get answersOptionalHint =>
      'Optional — add answer options, or leave them out and an administrator will add them during approval.';

  @override
  String answerOptionLabel(int number) {
    return 'Answer option $number';
  }

  @override
  String get answerOptionHint => 'Enter an answer option';

  @override
  String get addAnswerOption => 'Add answer option';

  @override
  String get removeAnswerOption => 'Remove answer option';

  @override
  String maxAnswerOptionsReached(int max) {
    return 'You can add at most $max answer options';
  }

  @override
  String get suggestAnswer => 'Suggest an answer';

  @override
  String get signInToSuggestAnswer => 'Sign in to suggest an answer';

  @override
  String get newAnswerSuggestionTitle => 'Suggest an Answer';

  @override
  String get suggestedAnswerLabel => 'Your answer';

  @override
  String get suggestedAnswerHint =>
      'Enter the answer option you want to add...';

  @override
  String get answerSubmissionCreated =>
      'Answer suggestion submitted for review';

  @override
  String get answerSubmissionFailed => 'Failed to submit the answer suggestion';

  @override
  String get answerSubmissions => 'Answer suggestions';

  @override
  String get adminAnswerSubmissions => 'Answer Suggestions';

  @override
  String get adminAnswerSubmissionsEmpty =>
      'There are no answer suggestions to review.';

  @override
  String get rejectAnswerSuggestion => 'Reject answer suggestion';

  @override
  String get rejectAnswerSuggestionConfirm =>
      'Are you sure you want to reject this answer suggestion? This action cannot be undone.';

  @override
  String get answerSuggestionApproved => 'Answer suggestion approved';

  @override
  String get answerSuggestionRejected => 'Answer suggestion rejected';

  @override
  String get answerSuggestionReviewFailed =>
      'Failed to review the answer suggestion';

  @override
  String get adminReviewQueue => 'Review Queue';

  @override
  String get reviewFilterLabel => 'Filter reviews by status';

  @override
  String get reviewFilterAll => 'All reviews';

  @override
  String get adminSubmissionsEmpty => 'There are no submissions to review.';

  @override
  String get adminSubmissionsLoadFailed => 'Failed to load submissions';

  @override
  String get approve => 'Approve';

  @override
  String get reject => 'Reject';

  @override
  String submittedBy(String id) {
    return 'Submitted by user $id';
  }

  @override
  String reviewedBy(String id) {
    return 'Reviewed by user $id';
  }

  @override
  String get submissionDetailsTitle => 'Submission Details';

  @override
  String get submissionApprovedMessage => 'Question approved';

  @override
  String get submissionRejectedMessage => 'Question rejected';

  @override
  String get approveFailed => 'Failed to approve the question';

  @override
  String get rejectFailed => 'Failed to reject the question';

  @override
  String get deleteQuestion => 'Delete Question';

  @override
  String get deleteQuestionConfirm =>
      'Are you sure you want to delete this question? This action cannot be undone.';

  @override
  String get deleteQuestionSuccess => 'Question deleted successfully';

  @override
  String get deleteQuestionFailed => 'Failed to delete the question';

  @override
  String get changeQuestion => 'Change Question';

  @override
  String get changeQuestionTitle => 'Change Question Text';

  @override
  String get currentQuestionText => 'Current question text';

  @override
  String get newQuestionText => 'New question text';

  @override
  String get changeQuestionSuccess => 'Question text changed successfully';

  @override
  String get changeQuestionFailed => 'Failed to change the question text';

  @override
  String get submissionAlreadyReviewed =>
      'This submission has already been reviewed.';

  @override
  String get answersNotVisible =>
      'The submitted answers are not available for review.';

  @override
  String get adminUsers => 'Users';

  @override
  String get adminUsersEmpty => 'There are no users to display.';

  @override
  String get adminUsersLoadFailed => 'Failed to load users';

  @override
  String adminUserId(String id) {
    return 'User $id';
  }

  @override
  String get adminUserDetailsTitle => 'User Details';

  @override
  String get adminUserDetailsLoadFailed => 'Failed to load user details';

  @override
  String get adminUserActiveStatus => 'Active';

  @override
  String get adminUserInactiveStatus => 'Inactive';

  @override
  String get activateUser => 'Activate';

  @override
  String get deactivateUser => 'Deactivate';

  @override
  String get activateUserSuccess => 'User activated';

  @override
  String get deactivateUserSuccess => 'User deactivated';

  @override
  String get activateUserFailed => 'Failed to activate user';

  @override
  String get deactivateUserFailed => 'Failed to deactivate user';

  @override
  String activateUserConfirm(String username) {
    return 'Activate $username?';
  }

  @override
  String deactivateUserConfirm(String username) {
    return 'Deactivate $username? They will receive account-locked responses on protected requests.';
  }

  @override
  String get promoteToQuestionAdmin => 'Promote to question admin';

  @override
  String promoteUserConfirm(String username) {
    return 'Promote $username to question admin?';
  }

  @override
  String promoteUserSuccess(String username) {
    return '$username is now a question admin. They must log in again or refresh before the new permissions apply.';
  }

  @override
  String get promoteUserFailed => 'Failed to promote user';

  @override
  String get promoteUserConflict =>
      'This user cannot be promoted. Refreshing the user details.';

  @override
  String get configuration => 'Configuration';

  @override
  String get appearance => 'Appearance';

  @override
  String get themeColor => 'Theme Color';

  @override
  String get view => 'View';

  @override
  String get themeModeSystem => 'System';

  @override
  String get themeModeLight => 'Light';

  @override
  String get themeModeDark => 'Dark';

  @override
  String get language => 'Language';

  @override
  String get languageSystem => 'System Language';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageGerman => 'German';

  @override
  String get colorDeepPurple => 'Deep Purple';

  @override
  String get colorBlue => 'Blue';

  @override
  String get colorTeal => 'Teal';

  @override
  String get colorGreen => 'Green';

  @override
  String get colorOrange => 'Orange';

  @override
  String get colorRed => 'Red';

  @override
  String get colorPink => 'Pink';

  @override
  String get colorCyan => 'Cyan';

  @override
  String get colorIndigo => 'Indigo';

  @override
  String get colorAmber => 'Amber';

  @override
  String get about => 'About';

  @override
  String appVersion(String version) {
    return 'Version $version';
  }

  @override
  String backendVersion(String version) {
    return 'Backend Version $version';
  }

  @override
  String get privacyStatement => 'Privacy Statement';

  @override
  String get privacyStatementUnavailable => 'Privacy statement unavailable';

  @override
  String introWelcomeTitle(String appName) {
    return 'Welcome to $appName';
  }

  @override
  String get introWelcomeDesc =>
      'A quick tour of the core features to get you started.';

  @override
  String get introVoteTitle => 'Vote';

  @override
  String get introVoteDesc =>
      'Browse questions and tap one to read it. Then pick an answer to cast your vote.';

  @override
  String get introStatsTitle => 'Statistics';

  @override
  String get introStatsDesc =>
      'After a question has received votes, the results page shows how everyone responded, broken down by age, nationality and other characteristics.';

  @override
  String get introSubmitTitle => 'Submit a Question';

  @override
  String get introSubmitDesc =>
      'Have something to ask? Open the \'My Submissions\' tab and tap the button to submit your own question for review.';

  @override
  String get introSuggestTitle => 'Suggest Answers';

  @override
  String get introSuggestDesc =>
      'Missing an option? Open a question and tap \'Suggest an answer\' to propose a new answer choice. An administrator reviews it before it appears.';

  @override
  String get introGetStarted => 'Get Started';

  @override
  String get introSkip => 'Skip';

  @override
  String get introNext => 'Next';

  @override
  String get showTutorial => 'Show Introduction';

  @override
  String get showTutorialDescription =>
      'Re-open the introduction tour that explains the core features of the app.';

  @override
  String get launcherIconLabel => 'App Icon';

  @override
  String get maintenanceTitle => 'Maintenance in progress';

  @override
  String get maintenanceMessage =>
      'The app is temporarily unavailable while we perform maintenance. Please try again shortly.';

  @override
  String maintenanceRetryIn(int seconds) {
    return 'Retrying automatically in $seconds s';
  }

  @override
  String get maintenanceRetryPaused =>
      'Automatic retries are paused. Tap Retry to check again.';

  @override
  String get maintenancePlannedTitle => 'Maintenance planned';

  @override
  String maintenancePlannedPeriod(String period) {
    return 'Scheduled: $period';
  }

  @override
  String get dismiss => 'Dismiss';

  @override
  String get adminMaintenance => 'Maintenance windows';

  @override
  String get adminMaintenanceEmpty => 'No maintenance windows are planned.';

  @override
  String get adminMaintenanceLoadFailed =>
      'Failed to load the maintenance windows';

  @override
  String get adminMaintenanceShowPast => 'Show past windows';

  @override
  String get adminMaintenanceHidePast => 'Hide past windows';

  @override
  String get adminMaintenanceNew => 'Plan maintenance';

  @override
  String get adminMaintenanceEditTitle => 'Edit window';

  @override
  String get adminMaintenanceStarts => 'Starts';

  @override
  String get adminMaintenanceEnds => 'Ends';

  @override
  String get adminMaintenanceInvalidPeriod =>
      'The end has to be after the start.';

  @override
  String get adminMaintenanceCancelWindow => 'Cancel window';

  @override
  String get adminMaintenanceCancelTitle => 'Cancel this window?';

  @override
  String get adminMaintenanceCancelConfirm =>
      'The window is withdrawn and is no longer announced to users.';

  @override
  String get adminMaintenanceSaved => 'Maintenance window saved';

  @override
  String get adminMaintenanceSaveFailed =>
      'The maintenance window could not be saved';

  @override
  String get adminMaintenanceCancelled => 'Maintenance window cancelled';

  @override
  String get adminMaintenanceCancelFailed =>
      'The maintenance window could not be cancelled';

  @override
  String get maintenanceWindowUpcoming => 'Upcoming';

  @override
  String get maintenanceWindowRunning => 'In progress';

  @override
  String get maintenanceWindowPast => 'Past';

  @override
  String maintenanceWindowPeriod(String period) {
    return 'Period: $period';
  }
}
