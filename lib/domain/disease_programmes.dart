/// Facility-clinician programme catalogue. Codes are deliberately explicit and
/// local: the register is bundled with the app so it works with the LAN down.
/// It is a workflow catalogue, not a replacement for clinical coding.
class DiseaseProgramme {
  final String id;
  final String name;
  final String description;
  final int defaultReviewDays;
  final List<String> stages;

  const DiseaseProgramme({
    required this.id,
    required this.name,
    required this.description,
    required this.defaultReviewDays,
    required this.stages,
  });
}

const List<DiseaseProgramme> kDiseaseProgrammes = [
  DiseaseProgramme(
    id: 'ncd-diabetes',
    name: 'Diabetes (NCD)',
    description: 'Glycaemic control, complication surveillance and medication review.',
    defaultReviewDays: 90,
    stages: ['enrolled', 'stabilising', 'controlled', 'complicated'],
  ),
  DiseaseProgramme(
    id: 'ncd-hypertension',
    name: 'Hypertension (NCD)',
    description: 'Blood-pressure targets, adherence and cardiovascular risk review.',
    defaultReviewDays: 90,
    stages: ['enrolled', 'titration', 'controlled', 'resistant'],
  ),
  DiseaseProgramme(
    id: 'hiv',
    name: 'HIV care',
    description: 'ART continuity, viral-load schedule and opportunistic infection screening.',
    defaultReviewDays: 90,
    stages: ['enrolled', 'initiation', 'stable', 'unsuppressed'],
  ),
  DiseaseProgramme(
    id: 'tb',
    name: 'Tuberculosis',
    description: 'Treatment phase, adherence and sputum follow-up.',
    defaultReviewDays: 30,
    stages: ['enrolled', 'intensive', 'continuation', 'completed'],
  ),
  DiseaseProgramme(
    id: 'anc',
    name: 'Antenatal care',
    description: 'Pregnancy follow-up, danger signs and delivery planning.',
    defaultReviewDays: 28,
    stages: ['booked', 'follow_up', 'high_risk', 'delivered'],
  ),
  DiseaseProgramme(
    id: 'general',
    name: 'General care plan',
    description: 'A care plan outside a named disease programme.',
    defaultReviewDays: 30,
    stages: ['active'],
  ),
];

class DiseaseProgrammeCatalog {
  static const List<DiseaseProgramme> all = kDiseaseProgrammes;

  static DiseaseProgramme byId(String id) => kDiseaseProgrammes.firstWhere(
        (p) => p.id == id,
        orElse: () => kDiseaseProgrammes.last,
      );

  static String label(String id) => byId(id).name;

  static DateTime nextReviewFrom(DateTime start, String programmeId) =>
      start.add(Duration(days: byId(programmeId).defaultReviewDays));
}
