import 'package:flutter/widgets.dart';

/// Process-wide revision for public question and answer data.
///
/// Administrative mutations increment the revision; public lists and details
/// use it to reload data even when they remained mounted below another route.
class QuestionCacheController extends ChangeNotifier {
  int _revision = 0;

  int get revision => _revision;

  void invalidate() {
    _revision++;
    notifyListeners();
  }
}
