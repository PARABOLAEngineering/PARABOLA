import 'package:flutter/material.dart';

import '../../l10n/parabola_l10n.dart';
import '../../theme.dart';
import 'case_document_editor.dart';
import 'document_presenter.dart';

/// A course: a case document whose `[[doc:<id>]]` lines list its lessons in order.
/// Shows the intro, the lessons with progress checkmarks, and presents one or all of them.
class CourseView extends StatefulWidget {
  /// Identifies the course for progress tracking (e.g. `caseId:noteId`).
  final String courseKey;
  final String title;
  final String text;
  final List<Map<String, dynamic>> docs;
  final List<Map<String, dynamic>> charts;
  final Map<String, Map<String, String>> chartFacts;
  final List<Map<String, dynamic>> sheets;

  const CourseView({
    super.key,
    required this.courseKey,
    required this.title,
    required this.text,
    required this.docs,
    this.charts = const [],
    this.chartFacts = const {},
    this.sheets = const [],
  });

  /// shortcut: progress lives in memory for the app session; persist it in the case if users ask.
  static final Map<String, Set<String>> progress = {};

  @override
  State<CourseView> createState() => _CourseViewState();
}

class _CourseViewState extends State<CourseView> {
  Set<String> get _done => CourseView.progress.putIfAbsent(widget.courseKey, () => {});

  void _present(String title, String text) => DocumentPresenter.open(
        context,
        title: title,
        text: text,
        charts: widget.charts,
        chartFacts: widget.chartFacts,
        sheets: widget.sheets,
      );

  @override
  Widget build(BuildContext context) {
    final ids = courseLessonIds(widget.text);
    final intro = widget.text.split('\n').where((l) => !kDocEmbed.hasMatch(l.trim())).join('\n').trim();
    final done = ids.where(_done.contains).length;
    final l10n = l10nOf(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          TextButton.icon(
            key: const Key('course_present'),
            onPressed: ids.isEmpty ? null : () => _present(widget.title, expandLessons(widget.text, widget.docs)),
            icon: const Icon(Icons.slideshow),
            label: Text(l10n.caseCoursePresent),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (intro.isNotEmpty)
            MarkdownDocumentView(
              text: intro,
              charts: widget.charts,
              chartFacts: widget.chartFacts,
              sheets: widget.sheets,
            ),
          const SizedBox(height: 12),
          Semantics(
            header: true,
            child: Text(l10n.caseCourseProgress(done, ids.length),
                key: const Key('course_progress'),
                style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.w800, fontSize: 16)),
          ),
          for (final (n, id) in ids.indexed)
            Builder(builder: (context) {
              final d = widget.docs.where((d) => '${d['id']}' == id).firstOrNull;
              final title = '${d?['title'] ?? l10n.caseCourseMissingDoc(id)}';
              return ListTile(
                key: Key('course_lesson_$id'),
                leading: Checkbox(
                  value: _done.contains(id),
                  semanticLabel: l10n.caseCourseLessonComplete(n + 1),
                  onChanged: (v) => setState(() => v == true ? _done.add(id) : _done.remove(id)),
                ),
                title: Text('${n + 1}. $title', style: TextStyle(color: AppTheme.text)),
                trailing: Icon(Icons.play_arrow, color: AppTheme.primary),
                onTap: d == null ? null : () => _present(title, '# $title\n---\n${d['content'] ?? ''}'),
              );
            }),
        ],
      ),
    );
  }
}
