/// A configurable, care-team-facing note layout. Field keys map to existing
/// clinical-note columns (reason, observations, assessment, plan, follow-up)
/// so changing wording never creates or drops a field in the record.
class SoapTemplate {
  final String id;
  final String name;
  final String noteType;
  final String description;
  final String reasonLabel;
  final String observationsLabel;
  final String assessmentLabel;
  final String planLabel;
  final String followUpLabel;
  final List<String> prompts;

  const SoapTemplate({
    required this.id,
    required this.name,
    required this.noteType,
    required this.description,
    required this.reasonLabel,
    required this.observationsLabel,
    required this.assessmentLabel,
    required this.planLabel,
    required this.followUpLabel,
    required this.prompts,
  });
}

/// Built-in facility-clinician templates. They configure wording and prompts;
/// fields remain the same structured headings, so notes can be compared.
const List<SoapTemplate> kSoapTemplates = [
  SoapTemplate(
    id: 'opd-soap',
    name: 'Outpatient SOAP',
    noteType: 'progress',
    description: 'General clinic encounter; reason → objective findings → assessment → plan',
    reasonLabel: 'Subjective · presenting complaint and history',
    observationsLabel: 'Objective · examination and investigations',
    assessmentLabel: 'Assessment · diagnosis or problem',
    planLabel: 'Plan · treatment, investigations and safety-net advice',
    followUpLabel: 'Follow-up · responsible team and review interval',
    prompts: ['Allergies checked', 'Diagnosis linked or coding gap flagged'],
  ),
  SoapTemplate(
    id: 'review',
    name: 'Chronic disease review',
    noteType: 'progress',
    description: 'Structured follow-up with explicit targets and next appointment',
    reasonLabel: 'Interval history and symptoms',
    observationsLabel: 'Home readings, weight, clinic observations',
    assessmentLabel: 'Control status and complications',
    planLabel: 'Prescription, education and escalation',
    followUpLabel: 'Next review interval and responsible team',
    prompts: ['Starts or changes today', 'Adherence and side effects', 'Self-management taught'],
  ),
  SoapTemplate(
    id: 'emergency',
    name: 'Emergency assessment',
    noteType: 'progress',
    description: 'Acute presentation; includes resuscitation concerns and immediate plan',
    reasonLabel: 'Arrival history, onset and mechanism of injury',
    observationsLabel: 'ABCDE, observations, point-of-care results',
    assessmentLabel: 'Working diagnoses and red flags',
    planLabel: 'Immediate treatment, observation and disposition',
    followUpLabel: 'Safety-net advice and next review',
    prompts: ['Allergies checked', 'Escalation criteria', 'Reassessment interval'],
  ),
  SoapTemplate(
    id: 'discharge',
    name: 'Discharge summary',
    noteType: 'discharge',
    description: 'Episode summary with medication reconciliation and safety-net plan',
    reasonLabel: 'Admission reason and relevant history',
    observationsLabel: 'Relevant investigations and hospital course',
    assessmentLabel: 'Discharge diagnoses with codes where coded',
    planLabel: 'Discharge medicines, monitoring and restrictions',
    followUpLabel: 'Follow-up destination and instructions',
    prompts: ['Medication reconciled', 'Patient understands warning signs', 'Transport settled'],
  ),
];

/// The same vocabulary, one form for every note. This is the raw model that
/// [narrative] renders into the existing immutable clinical-note body.
class StructuredNote {
  final String reason;
  final String observations;
  final String assessment;
  final String plan;
  final String followUp;

  const StructuredNote({
    required this.reason,
    required this.observations,
    required this.assessment,
    required this.plan,
    required this.followUp,
  });

  bool get hasContent => [reason, observations, assessment, plan, followUp]
      .any((field) => field.trim().isNotEmpty);

  /// True only when every non-blank paragraph is recognised as a labelled
  /// section. A draft written as a free-text note should be inspected rather
  /// than silently narrowed to the structured fields when it is reopened.
  static bool isStructured(String body) {
    final claimed = <String>{};
    for (final t in kSoapTemplates) {
      final parsed = fromNarrative(body, t);
      for (final value in [parsed.reason, parsed.observations, parsed.assessment,
        parsed.plan, parsed.followUp]) {
        for (final line in value.split('\n')) {
          if (line.trim().isNotEmpty) claimed.add(line.trim());
        }
      }
    }
    final headings = <String>{
      for (final t in kSoapTemplates)
        ...[t.reasonLabel, t.observationsLabel, t.assessmentLabel, t.planLabel, t.followUpLabel],
    };
    var hasText = false;
    for (final line in body.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || headings.contains(trimmed.replaceFirst(RegExp(r':$'), ''))) {
        continue;
      }
      if (!claimed.contains(trimmed)) return false;
      hasText = true;
    }
    return hasText;
  }

  String narrative(SoapTemplate template) {
    final sections = <String>[];
    void add(String label, String text) {
      final clean = text.trim();
      if (clean.isNotEmpty) sections.add('$label:\n$clean');
    }

    add(template.reasonLabel, reason);
    add(template.observationsLabel, observations);
    add(template.assessmentLabel, assessment);
    add(template.planLabel, plan);
    add(template.followUpLabel, followUp);
    return sections.join('\n\n');
  }

  /// Used when a draft contains earlier template wording. Every known heading
  /// is read, so changing a template does not hide existing draft content.
  static StructuredNote fromAnyTemplate(String body, SoapTemplate current) {
    String merged(String Function(SoapTemplate) get) {
      final chunks = <String>[];
      for (final t in [current, ...kSoapTemplates]) {
        final value = get(t).trim();
        if (value.isNotEmpty && !chunks.contains(value)) chunks.add(value);
      }
      return chunks.join('\n\n');
    }
    return StructuredNote(
      reason: merged((t) => fromNarrative(body, t).reason),
      observations: merged((t) => fromNarrative(body, t).observations),
      assessment: merged((t) => fromNarrative(body, t).assessment),
      plan: merged((t) => fromNarrative(body, t).plan),
      followUp: merged((t) => fromNarrative(body, t).followUp),
    );
  }

  /// Restore the editable form when a draft is reopened. Section labels in
  /// historical notes may have changed with template configuration; the
  /// known headings are matched, not position assumptions.
  static StructuredNote fromNarrative(String body, SoapTemplate template) {
    final headings = <String>[];
    for (final t in [template, ...kSoapTemplates]) {
      for (final h in [t.reasonLabel, t.observationsLabel, t.assessmentLabel,
        t.planLabel, t.followUpLabel]) {
        if (!headings.contains(h)) headings.add(h);
      }
    }
    final found = <String, List<String>>{};
    String? current;
    for (final line in body.split('\n')) {
      final head = line.endsWith(':') ? line.substring(0, line.length - 1) : null;
      if (head != null && headings.contains(head)) {
        current = head;
        found.putIfAbsent(current, () => []);
      } else if (current != null) {
        found[current]!.add(line);
      }
    }
    String section(String h) => (found[h] ?? const []).join('\n').trim();
    return StructuredNote(
      reason: section(template.reasonLabel),
      observations: section(template.observationsLabel),
      assessment: section(template.assessmentLabel),
      plan: section(template.planLabel),
      followUp: section(template.followUpLabel),
    );
  }
}
