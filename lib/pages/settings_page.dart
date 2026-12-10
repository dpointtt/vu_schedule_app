import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vu_schedule_app/db/app_database.dart';
import 'package:vu_schedule_app/db/database.dart';
import 'package:vu_schedule_app/db/repositories/schedule_repository.dart';
import 'package:vu_schedule_app/pages/settings_selection_page.dart';
import 'package:vu_schedule_app/pages/hidden_subjects_page.dart';
import 'package:vu_schedule_app/pages/subgroups_selection_page.dart';
import 'package:vu_schedule_app/parser/schedule_parser.dart';
import 'package:vu_schedule_app/styles/colors.dart';

import '../l10n/app_localizations.dart';
import '../storage/app_language.dart';
import '../storage/settings_repository.dart';
import '../storage/storage_service.dart';
import '../storage/user_settings.dart';

String _formatDate(DateTime date) {
  final day = date.day.toString().padLeft(2, '0');
  final month = date.month.toString().padLeft(2, '0');
  return '$day.$month.${date.year}';
}

class SettingsPage extends StatefulWidget {
  final ValueChanged<AppLanguage>? onLanguageChanged;

  const SettingsPage({super.key, required this.onLanguageChanged});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _isLoading = false;

  UserSettings? settings;

  bool settingsChanged = false;

  final ScheduleRepository scheduleRepository = ScheduleRepository(database);

  Schedule? activeSchedule;
  List<Schedule> additionalSchedules = [];
  Map<int, ScheduleStats> additionalStats = {};
  ScheduleStats stats = ScheduleStats(
    eventsCount: 0,
    subjectsCount: 0,
    firstEventStart: null,
    lastEventStart: null,
  );

  @override
  void initState() {
    super.initState();

    _loadScheduleData();
    _loadSettings();
  }

  Future<void> _loadScheduleData() async {
    final schedules = await scheduleRepository.getAllSchedules();
    final additionalIds = await StorageService.getAdditionalScheduleIds();
    final active = await scheduleRepository.getActiveSchedule();
    final additional = schedules
        .where((schedule) => additionalIds.contains(schedule.id))
        .toList();
    final loadedAdditionalStats = <int, ScheduleStats>{};
    for (final schedule in additional) {
      loadedAdditionalStats[schedule.id] = await scheduleRepository
          .getStatsForSchedule(schedule.id);
    }
    final loadedStats = active != null
        ? await scheduleRepository.getStatsForSchedule(active.id)
        : ScheduleStats(
            eventsCount: 0,
            subjectsCount: 0,
            firstEventStart: null,
            lastEventStart: null,
          );

    if (!mounted) return;

    setState(() {
      additionalSchedules = additional;
      additionalStats = loadedAdditionalStats;
      activeSchedule = active;
      stats = loadedStats;
    });
  }

  Future<void> _loadSettings() async {
    final loaded = await SettingsRepository.load();

    if (!mounted) return;

    setState(() {
      settings = loaded;
    });
  }

  Future<void> _selectIcsFile({bool additional = false}) async {
    await _runAsyncAction(() async {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['ics'],
      );

      if (file == null) return;

      final bytes = await file.readAsBytes();
      final content = utf8.decode(bytes);

      final parser = ScheduleParser();
      final schedule = parser.parse(content);

      if (schedule.events.isEmpty) {
        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.parsingError)),
        );

        return;
      }

      final scheduleName =
          schedule.name ??
          AppLocalizations.of(
            context,
          )!.scheduleUnnamed(_formatDate(DateTime.now()));
      if (additional) {
        final additionalIds = await StorageService.getAdditionalScheduleIds();
        final existing = await scheduleRepository.getScheduleByName(
          scheduleName,
        );
        if (existing != null && additionalIds.contains(existing.id)) {
          await scheduleRepository.reImportAdditionalSchedule(
            schedule,
            existing.id,
          );
        } else {
          final added = await scheduleRepository.addAdditionalSchedule(
            schedule,
            scheduleName,
          );
          additionalIds.add(added.id);
          await StorageService.setAdditionalScheduleIds(additionalIds);
        }
      } else {
        final existingSchedule = await scheduleRepository.getScheduleByName(
          scheduleName,
        );

        if (existingSchedule != null) {
          if (!mounted) return;

          final shouldImportAgain = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              backgroundColor: secondaryColor,
              title: Text(
                AppLocalizations.of(context)!.scheduleAlreadyExistsTitle,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: textColor,
                ),
              ),
              content: Text(
                AppLocalizations.of(
                  context,
                )!.scheduleAlreadyExistsMessage(scheduleName),
                style: TextStyle(color: textColor),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text(
                    AppLocalizations.of(context)!.cancel,
                    style: TextStyle(color: textColor.withValues(alpha: 0.6)),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  child: Text(
                    AppLocalizations.of(context)!.upload,
                    style: TextStyle(color: accentColor),
                  ),
                ),
              ],
            ),
          );

          if (shouldImportAgain != true) return;

          await scheduleRepository.reImportEvents(
            schedule,
            existingSchedule.id,
          );
        } else {
          await scheduleRepository.importEvents(schedule, scheduleName);
        }
      }

      settingsChanged = true;

      await _loadScheduleData();
    });
  }

  Future<void> _selectLanguage() async {
    final selected = await Navigator.push<AppLanguage>(
      context,
      MaterialPageRoute(
        builder: (_) => SettingsSelectionPage<AppLanguage>(
          title: AppLocalizations.of(context)!.language,
          items: AppLanguage.values,
          selected: settings?.appLanguage,
          labelBuilder: (language) => language.name,
          onSelected: (language) {
            Navigator.pop(context, language);
          },
        ),
      ),
    );

    if (selected == null) return;
    if (selected == settings?.appLanguage) return;

    await StorageService.setLanguage(selected);

    settingsChanged = true;

    widget.onLanguageChanged?.call(selected);

    await _loadSettings();
  }

  Future<void> _openSubgroupsSelection() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SubgroupsSelectionPage()),
    );

    settingsChanged = true;
  }

  Future<void> _openHiddenSubjects() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const HiddenSubjectsPage()),
    );
    settingsChanged = true;
    await _loadSettings();
  }

  Future<void> _confirmDeleteAdditionalSchedule(Schedule schedule) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: secondaryColor,
        title: Text(
          l10n.removeAdditionalCalendarTitle,
          style: TextStyle(color: textColor, fontWeight: FontWeight.bold),
        ),
        content: Text(
          l10n.removeAdditionalCalendarMessage(schedule.scheduleName),
          style: TextStyle(color: textColor),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel, style: TextStyle(color: textColor)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              l10n.remove,
              style: const TextStyle(color: Colors.redAccent),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await _runAsyncAction(() async {
      await scheduleRepository.deleteAdditionalSchedule(schedule.id);
      final ids = await StorageService.getAdditionalScheduleIds();
      ids.remove(schedule.id);
      await StorageService.setAdditionalScheduleIds(ids);
      settingsChanged = true;
      await _loadScheduleData();
    });
  }

  Future<void> _confirmDeleteMainSchedule() async {
    final schedule = activeSchedule;
    if (schedule == null) return;

    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: secondaryColor,
        title: Text(
          l10n.removeMainScheduleTitle,
          style: TextStyle(color: textColor, fontWeight: FontWeight.bold),
        ),
        content: Text(
          l10n.removeMainScheduleMessage(schedule.scheduleName),
          style: TextStyle(color: textColor),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel, style: TextStyle(color: textColor)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              l10n.remove,
              style: const TextStyle(color: Colors.redAccent),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await _runAsyncAction(() async {
      final additionalIds = await StorageService.getAdditionalScheduleIds();
      await scheduleRepository.deleteMainScheduleAndAdditional(
        schedule.id,
        additionalIds,
      );
      await StorageService.setAdditionalScheduleIds({});
      settingsChanged = true;
      await _loadScheduleData();
    });
  }

  Future<void> _showScheduleSourceInfo() async {
    await showModalBottomSheet(
      context: context,
      backgroundColor: secondaryColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              AppLocalizations.of(context)!.whereToGetSchedule,
              style: TextStyle(
                color: textColor,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              AppLocalizations.of(context)!.scheduleSourceInstructions,
              style: TextStyle(
                color: textColor.withValues(alpha: 0.8),
                fontSize: 14,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'https://tvarkarasciai.vu.lt',
                    style: TextStyle(
                      color: accentColor,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  icon: Icon(
                    Icons.copy,
                    color: textColor.withValues(alpha: 0.6),
                  ),
                  onPressed: () {
                    Clipboard.setData(
                      const ClipboardData(text: 'https://tvarkarasciai.vu.lt'),
                    );
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(AppLocalizations.of(context)!.linkCopied),
                      ),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _runAsyncAction(Future<void> Function() action) async {
    if (_isLoading) return;

    setState(() {
      _isLoading = true;
    });

    try {
      await action();
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (settings == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Stack(
      children: [
        Scaffold(
          backgroundColor: backgroundColor,

          appBar: AppBar(
            backgroundColor: backgroundColor,
            elevation: 0,
            leading: BackButton(
              onPressed: () {
                Navigator.pop(context, settingsChanged);
              },
              color: textColor,
            ),
            title: Text(
              AppLocalizations.of(context)!.settings,
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w700,
                color: textColor,
              ),
            ),
          ),

          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
            children: [
              _SectionTitle(AppLocalizations.of(context)!.scheduleSectionTitle),

              const SizedBox(height: 14),

              _CalendarStackCard(
                activeSchedule: activeSchedule,
                stats: stats,
                additionalSchedules: additionalSchedules,
                additionalStats: additionalStats,
                onDelete: _confirmDeleteAdditionalSchedule,
                onDeleteMain: _confirmDeleteMainSchedule,
                onUploadMain: () => _selectIcsFile(),
                onAdd: activeSchedule == null
                    ? null
                    : () => _selectIcsFile(additional: true),
              ),

              const SizedBox(height: 12),

              _ActionButton(
                icon: Icons.help_outline,
                label: AppLocalizations.of(context)!.whereToGetSchedule,
                onTap: _showScheduleSourceInfo,
              ),

              const SizedBox(height: 30),

              _SectionTitle(AppLocalizations.of(context)!.academicSettings),

              const SizedBox(height: 14),

              _SettingsCard(
                children: [
                  _SettingsTile(
                    title: AppLocalizations.of(context)!.subgroups,
                    value: AppLocalizations.of(context)!.chooseSubgroups,
                    enabled: stats.subjectsCount > 0,
                    onTap: _openSubgroupsSelection,
                  ),
                  _SettingsTile(
                    title: AppLocalizations.of(context)!.hiddenSubjects,
                    value: AppLocalizations.of(
                      context,
                    )!.hiddenSubjectsDescription,
                    enabled: stats.subjectsCount > 0,
                    onTap: _openHiddenSubjects,
                  ),
                ],
              ),

              const SizedBox(height: 30),

              _SectionTitle(AppLocalizations.of(context)!.preferences),

              const SizedBox(height: 14),

              _SettingsCard(
                children: [
                  _SettingsTile(
                    title: AppLocalizations.of(context)!.language,
                    value: settings!.appLanguage.name,
                    enabled: true,
                    onTap: _selectLanguage,
                  ),
                ],
              ),
            ],
          ),
        ),
        if (_isLoading)
          Container(
            color: Colors.black.withValues(alpha: 0.3),
            child: const Center(child: CircularProgressIndicator()),
          ),
      ],
    );
  }
}

class _CalendarStackCard extends StatelessWidget {
  final Schedule? activeSchedule;
  final ScheduleStats stats;
  final List<Schedule> additionalSchedules;
  final Map<int, ScheduleStats> additionalStats;
  final ValueChanged<Schedule> onDelete;
  final VoidCallback onDeleteMain;
  final VoidCallback onUploadMain;
  final VoidCallback? onAdd;

  const _CalendarStackCard({
    required this.activeSchedule,
    required this.stats,
    required this.additionalSchedules,
    required this.additionalStats,
    required this.onDelete,
    required this.onDeleteMain,
    required this.onUploadMain,
    required this.onAdd,
  });

  Color _rowColor(int depth) => Color.lerp(
    secondaryColor,
    Colors.black,
    (depth * 0.07).clamp(0.0, 0.7).toDouble(),
  )!;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: secondaryColor,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: textColor.withValues(alpha: 0.08)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _CalendarRow(
            scheduleName:
                activeSchedule?.scheduleName ??
                AppLocalizations.of(context)!.scheduleMissing,
            stats: stats,
            color: secondaryColor,
            isMain: true,
            isMissing: activeSchedule == null,
            onDelete: activeSchedule == null ? null : onDeleteMain,
            onUpload: onUploadMain,
          ),
          for (var index = 0; index < additionalSchedules.length; index++)
            _CalendarRow(
              scheduleName: additionalSchedules[index].scheduleName,
              stats: additionalStats[additionalSchedules[index].id]!,
              color: _rowColor(index + 1),
              onDelete: () => onDelete(additionalSchedules[index]),
            ),
          _AddCalendarRow(
            color: _rowColor(additionalSchedules.length + 1),
            onTap: onAdd,
          ),
        ],
      ),
    );
  }
}

class _CalendarRow extends StatelessWidget {
  final String scheduleName;
  final ScheduleStats stats;
  final Color color;
  final bool isMain;
  final bool isMissing;
  final VoidCallback? onDelete;
  final VoidCallback? onUpload;

  const _CalendarRow({
    required this.scheduleName,
    required this.stats,
    required this.color,
    this.isMain = false,
    this.isMissing = false,
    this.onDelete,
    this.onUpload,
  });

  @override
  Widget build(BuildContext context) {
    final muted = textColor.withValues(alpha: 0.65);
    return Container(
      color: color,
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: isMain ? 17 : 14),
      child: Row(
        children: [
          if (isMain)
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(Icons.calendar_month, color: textColor, size: 38),
                Positioned(
                  right: -5,
                  top: -5,
                  child: Icon(
                    isMissing ? Icons.warning_rounded : Icons.check_circle,
                    color: isMissing ? Colors.amber : Colors.green,
                    size: 18,
                  ),
                ),
              ],
            )
          else
            Icon(Icons.calendar_month_outlined, color: muted, size: 28),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  scheduleName,
                  style: TextStyle(
                    color: textColor,
                    fontSize: isMain ? 16 : 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (!isMissing) ...[
                  const SizedBox(height: 4),
                  Text(
                    AppLocalizations.of(
                      context,
                    )!.scheduleStats(stats.eventsCount, stats.subjectsCount),
                    style: TextStyle(color: muted, fontSize: 13),
                  ),
                  if (stats.firstEventStart != null &&
                      stats.lastEventStart != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      AppLocalizations.of(context)!.scheduleDateRange(
                        _formatDate(stats.lastEventStart!),
                        _formatDate(stats.firstEventStart!),
                      ),
                      style: TextStyle(color: muted, fontSize: 13),
                    ),
                  ],
                ],
              ],
            ),
          ),
          if (isMain && isMissing)
            IconButton(
              tooltip: AppLocalizations.of(context)!.uploadSchedule,
              onPressed: onUpload,
              icon: Icon(Icons.upload_file, color: textColor),
            )
          else if (isMain)
            IconButton(
              tooltip: AppLocalizations.of(context)!.remove,
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
            )
          else
            IconButton(
              tooltip: AppLocalizations.of(context)!.remove,
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
            ),
        ],
      ),
    );
  }
}

class _AddCalendarRow extends StatelessWidget {
  final Color color;
  final VoidCallback? onTap;

  const _AddCalendarRow({required this.color, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Material(
      color: color,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: double.infinity,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.add,
                  color: textColor.withValues(alpha: onTap == null ? 0.4 : 1.0),
                ),
                const SizedBox(width: 8),
                Text(
                  l10n.additionalCalendar,
                  style: TextStyle(
                    color: textColor.withValues(
                      alpha: onTap == null ? 0.4 : 1.0,
                    ),
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: Material(
        color: secondaryColor,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            child: Row(
              children: [
                Icon(icon, color: textColor, size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: textColor,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Icon(
                  Icons.chevron_right,
                  color: textColor.withValues(alpha: 0.4),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;

  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Text(
        text,
        style: TextStyle(
          color: accentColor,
          fontSize: 16,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.5,
        ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  final List<Widget> children;

  const _SettingsCard({required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: secondaryColor,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: textColor.withValues(alpha: 0.08)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }
}

class _SettingsTile extends StatelessWidget {
  final String title;
  final String value;
  final bool enabled;
  final VoidCallback? onTap;

  const _SettingsTile({
    required this.title,
    required this.value,
    required this.enabled,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final opacity = enabled ? 1.0 : 0.35;

    return InkWell(
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
        child: Row(
          children: [
            Expanded(
              child: Opacity(
                opacity: opacity,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: textColor,
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                    ),

                    const SizedBox(height: 4),

                    Text(
                      value,
                      style: TextStyle(
                        color: textColor.withValues(alpha: 0.7),
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            Opacity(
              opacity: opacity,
              child: Icon(
                Icons.chevron_right,
                color: textColor.withValues(alpha: 0.7),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
