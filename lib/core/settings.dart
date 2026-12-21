import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'dates.dart';
import 'paths.dart';

/// How one list is shown (Today, a project, a label, a filter…).
class ViewPrefs {
  ViewPrefs({this.layout = 'list', this.group = 'default', this.sort = 'manual', this.desc = false, this.showDone = false});

  /// 'list', 'board', 'grid' or 'calendar'.
  String layout;

  /// 'default', 'none', 'project', 'priority', 'date', 'label'.
  String group;

  /// 'manual', 'date', 'priority', 'name', 'added'.
  String sort;
  bool desc;
  bool showDone;

  Map<String, Object?> toJson() => {'layout': layout, 'group': group, 'sort': sort, 'desc': desc, 'showDone': showDone};
  static ViewPrefs fromJson(Object? j) {
    if (j is! Map) return ViewPrefs();
    return ViewPrefs(
      layout: j['layout'] as String? ?? 'list',
      group: j['group'] as String? ?? 'default',
      sort: j['sort'] as String? ?? 'manual',
      desc: j['desc'] == true,
      showDone: j['showDone'] == true,
    );
  }
}

/// Settings, kept in settings.json in the data folder.
class Settings extends ChangeNotifier {
  Settings._();
  static final Settings I = Settings._();

  int weekStart = 1;
  bool dayFirst = true;
  bool h24 = true;

  /// The screen Docket opens on: 'today', 'inbox' or 'upcoming'.
  String home = 'today';

  /// A reminder for every task with a time: minutes before (-1 = none).
  int autoReminder = 0;
  bool closeToTray = true;

  /// The version that ran last, to say "Updated to …" after an update.
  String lastVersion = '';
  bool startWithWindows = false;
  bool notifications = true;

  /// Productivity goals and the days that don't count against a streak.
  int dailyGoal = 5;
  int weeklyGoal = 25;
  List<int> daysOff = [6, 7];
  bool karma = true;
  bool vacation = false;

  /// Upcoming: how many days ahead it shows.
  int upcomingDays = 60;
  String currency = 'GBP';

  /// Remember the Todoist API token for importing again later.
  String todoistToken = '';

  /// Layout memory.
  double sidebarWidth = 300;
  double detailWidth = 400;

  /// The widest the task list gets before it sits centred with margins.
  double listWidth = 1000;
  bool railHidden = false;
  bool sidebarHidden = false;
  Map<String, Object?> windowState = {};
  final Map<String, ViewPrefs> views = {};

  /// Calendar: 'day', 'week' or 'month'; show completed tasks.
  String calMode = 'week';
  bool calShowDone = true;
  bool calShowPayments = true;

  DateOpts get dateOpts => DateOpts(weekStart: weekStart, dayFirst: dayFirst);

  ViewPrefs view(String key, {String defaultLayout = 'list'}) => views[key] ??= ViewPrefs(layout: defaultLayout);

  void load() {
    try {
      final f = File(AppPaths.I.settingsFile);
      if (!f.existsSync()) return;
      final m = jsonDecode(f.readAsStringSync()) as Map;
      weekStart = (m['weekStart'] as num?)?.toInt() ?? weekStart;
      dayFirst = m['dayFirst'] as bool? ?? dayFirst;
      h24 = m['h24'] as bool? ?? h24;
      home = m['home'] as String? ?? home;
      autoReminder = (m['autoReminder'] as num?)?.toInt() ?? autoReminder;
      closeToTray = m['closeToTray'] as bool? ?? closeToTray;
      lastVersion = m['lastVersion'] as String? ?? lastVersion;
      startWithWindows = m['startWithWindows'] as bool? ?? startWithWindows;
      notifications = m['notifications'] as bool? ?? notifications;
      dailyGoal = (m['dailyGoal'] as num?)?.toInt() ?? dailyGoal;
      weeklyGoal = (m['weeklyGoal'] as num?)?.toInt() ?? weeklyGoal;
      daysOff = [for (final d in (m['daysOff'] as List? ?? daysOff)) (d as num).toInt()];
      karma = m['karma'] as bool? ?? karma;
      vacation = m['vacation'] as bool? ?? vacation;
      upcomingDays = (m['upcomingDays'] as num?)?.toInt() ?? upcomingDays;
      currency = m['currency'] as String? ?? currency;
      todoistToken = m['todoistToken'] as String? ?? '';
      sidebarWidth = ((m['sidebarWidth'] as num?)?.toDouble() ?? sidebarWidth).clamp(240, 480);
      // The old default was narrower; it moves to the new one.
      if (sidebarWidth == 250) sidebarWidth = 300;
      listWidth = ((m['listWidth'] as num?)?.toDouble() ?? listWidth).clamp(600, 4000);
      detailWidth = ((m['detailWidth'] as num?)?.toDouble() ?? detailWidth).clamp(320, 720);
      railHidden = m['railHidden'] as bool? ?? false;
      sidebarHidden = m['sidebarHidden'] as bool? ?? false;
      windowState = (m['window'] as Map?)?.cast<String, Object?>() ?? {};
      calMode = m['calMode'] as String? ?? calMode;
      calShowDone = m['calShowDone'] as bool? ?? calShowDone;
      calShowPayments = m['calShowPayments'] as bool? ?? calShowPayments;
      final v = m['views'];
      if (v is Map) {
        for (final e in v.entries) {
          views[e.key as String] = ViewPrefs.fromJson(e.value);
        }
      }
    } catch (_) {}
  }

  void save() {
    try {
      writeStringSafelySync(
        AppPaths.I.settingsFile,
        const JsonEncoder.withIndent('  ').convert({
          'weekStart': weekStart,
          'dayFirst': dayFirst,
          'h24': h24,
          'home': home,
          'autoReminder': autoReminder,
          'closeToTray': closeToTray,
          'lastVersion': lastVersion,
          'startWithWindows': startWithWindows,
          'notifications': notifications,
          'dailyGoal': dailyGoal,
          'weeklyGoal': weeklyGoal,
          'daysOff': daysOff,
          'karma': karma,
          'vacation': vacation,
          'upcomingDays': upcomingDays,
          'currency': currency,
          'todoistToken': todoistToken,
          'sidebarWidth': sidebarWidth,
          'listWidth': listWidth,
          'detailWidth': detailWidth,
          'railHidden': railHidden,
          'sidebarHidden': sidebarHidden,
          'window': windowState,
          'calMode': calMode,
          'calShowDone': calShowDone,
          'calShowPayments': calShowPayments,
          'views': {for (final e in views.entries) e.key: e.value.toJson()},
        }),
      );
    } catch (_) {}
    notifyListeners();
  }

  void resetToDefaults() {
    final keepWindow = windowState;
    final token = todoistToken;
    weekStart = 1;
    dayFirst = true;
    h24 = true;
    home = 'today';
    autoReminder = 0;
    closeToTray = true;
    startWithWindows = false;
    notifications = true;
    dailyGoal = 5;
    weeklyGoal = 25;
    daysOff = [6, 7];
    karma = true;
    vacation = false;
    upcomingDays = 60;
    currency = 'GBP';
    sidebarWidth = 300;
    listWidth = 1000;
    detailWidth = 400;
    railHidden = false;
    sidebarHidden = false;
    views.clear();
    calMode = 'week';
    calShowDone = true;
    calShowPayments = true;
    windowState = keepWindow;
    todoistToken = token;
    save();
  }
}
