import 'package:flutter/material.dart';
import 'package:vu_schedule_app/db/database.dart';
import 'package:vu_schedule_app/db/repositories/schedule_repository.dart';
import 'package:vu_schedule_app/l10n/app_localizations.dart';
import 'package:vu_schedule_app/storage/storage_service.dart';
import 'package:vu_schedule_app/styles/colors.dart';

class HiddenSubjectsPage extends StatefulWidget {
  const HiddenSubjectsPage({super.key});

  @override
  State<HiddenSubjectsPage> createState() => _HiddenSubjectsPageState();
}

class _HiddenSubjectsPageState extends State<HiddenSubjectsPage> {
  final ScheduleRepository _repository = ScheduleRepository(database);
  List<String> _subjects = [];
  Set<String> _hidden = {};
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final schedule = await _repository.getActiveSchedule();
    final scheduleIds = await StorageService.getAdditionalScheduleIds();
    if (schedule != null) scheduleIds.add(schedule.id);
    final subjects = <String>{};
    final latestEventBySubject = <String, DateTime>{};
    for (final scheduleId in scheduleIds) {
      final scheduleSubjects = await _repository.getSubjectsForSchedule(
        scheduleId,
      );
      final titleById = {
        for (final subject in scheduleSubjects) subject.id: subject.title,
      };
      subjects.addAll(scheduleSubjects.map((subject) => subject.title));

      for (final event in await _repository.getEventsForSchedule(scheduleId)) {
        final title = titleById[event.subjectId];
        if (title == null ||
            (latestEventBySubject[title]?.isAfter(event.start) ?? false)) {
          continue;
        }
        latestEventBySubject[title] = event.start;
      }
    }
    final hidden = await StorageService.getHiddenSubjects();
    if (!mounted) return;
    setState(() {
      _subjects = subjects.toList()
        ..sort((a, b) {
          final byDate = (latestEventBySubject[b] ?? DateTime(0)).compareTo(
            latestEventBySubject[a] ?? DateTime(0),
          );
          return byDate != 0 ? byDate : a.compareTo(b);
        });
      _hidden = hidden;
      _isLoading = false;
    });
  }

  Future<void> _toggle(String subject) async {
    setState(() {
      if (!_hidden.add(subject)) _hidden.remove(subject);
    });
    await StorageService.setHiddenSubjects(_hidden);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: AppBar(
        backgroundColor: backgroundColor,
        elevation: 0,
        iconTheme: IconThemeData(color: textColor),
        title: Text(l10n.hiddenSubjects, style: TextStyle(color: textColor)),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _subjects.isEmpty
          ? Center(
              child: Text(
                l10n.subgroupsSelectionEmpty,
                style: TextStyle(color: textColor, fontSize: 16),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: _subjects.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final subject = _subjects[index];
                return Material(
                  color: secondaryColor,
                  borderRadius: BorderRadius.circular(14),
                  child: CheckboxListTile(
                    value: _hidden.contains(subject),
                    onChanged: (_) => _toggle(subject),
                    title: Text(subject, style: TextStyle(color: textColor)),
                    activeColor: accentColor,
                    checkColor: Colors.white,
                    side: const BorderSide(color: Colors.white),
                    controlAffinity: ListTileControlAffinity.trailing,
                  ),
                );
              },
            ),
    );
  }
}
