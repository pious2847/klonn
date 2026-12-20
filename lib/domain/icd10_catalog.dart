/// A deliberately explicit local ICD-10 reference, not a live WHO/ICD API.
/// The catalogue is bundled so coding stays usable when the LAN is down.
///
/// It supports type-ahead and code validation; it is **not** an official
/// complete ICD-10 classification or a coding/billing decision.
class IcdCode {
  final String code;
  final String label;

  const IcdCode(this.code, this.label);
}

const List<IcdCode> kIcd10Catalog = [
  IcdCode('A09', 'Infectious gastroenterocolitis and diarrhoea'),
  IcdCode('A15.0', 'Pulmonary tuberculosis, sputum confirmed'),
  IcdCode('A41.9', 'Sepsis, organism unspecified'),
  IcdCode('A90', 'Dengue fever'),
  IcdCode('B50.9', 'Plasmodium falciparum malaria, unspecified'),
  IcdCode('B54', 'Unspecified malaria'),
  IcdCode('B20', 'HIV disease resulting in infectious and parasitic disease'),
  IcdCode('E11.9', 'Type 2 diabetes mellitus without complications'),
  IcdCode('E11.65', 'Type 2 diabetes mellitus with hyperglycaemia'),
  IcdCode('E43', 'Unspecified severe protein-energy malnutrition'),
  IcdCode('E86', 'Volume depletion'),
  IcdCode('F31.9', 'Bipolar disorder, current episode unspecified'),
  IcdCode('F32.0', 'Mild depressive episode'),
  IcdCode('F32.1', 'Moderate depressive episode'),
  IcdCode('F41.1', 'Generalised anxiety disorder'),
  IcdCode('G40.9', 'Epilepsy, unspecified'),
  IcdCode('G43.9', 'Migraine, unspecified'),
  IcdCode('I10', 'Essential (primary) hypertension'),
  IcdCode('I48.91', 'Atrial fibrillation, unspecified'),
  IcdCode('I50.9', 'Heart failure, unspecified'),
  IcdCode('I63.9', 'Cerebral infarction, unspecified'),
  IcdCode('J00', 'Acute nasopharyngitis (common cold)'),
  IcdCode('J06.9', 'Acute upper respiratory infection, unspecified'),
  IcdCode('J18.9', 'Pneumonia, unspecified organism'),
  IcdCode('J45.9', 'Asthma, unspecified'),
  IcdCode('K21.9', 'Gastro-oesophageal reflux disease without oesophagitis'),
  IcdCode('K29.7', 'Gastritis, unspecified'),
  IcdCode('K52.9', 'Noninfective gastroenteritis and colitis'),
  IcdCode('N17.9', 'Acute kidney failure, unspecified'),
  IcdCode('N18.9', 'Chronic kidney disease, unspecified'),
  IcdCode('N39.0', 'Urinary tract infection, site not specified'),
  IcdCode('O21.0', 'Mild hyperemesis gravidarum'),
  IcdCode('O80', 'Encounter for full-term uncomplicated delivery'),
  IcdCode('R05', 'Cough'),
  IcdCode('R07.9', 'Chest pain, unspecified'),
  IcdCode('R10.4', 'Other and unspecified abdominal pain'),
  IcdCode('R42', 'Dizziness and giddiness'),
  IcdCode('R50.9', 'Pyrexia of unknown origin'),
  IcdCode(
    'S06.0X0',
    'Concussion without loss of consciousness, initial encounter',
  ),
  IcdCode(
    'S72.001A',
    'Fracture of unspecified part of right femur, initial encounter',
  ),
  IcdCode(
    'Z00.00',
    'General adult medical examination without abnormal findings',
  ),
  IcdCode('Z3A.00', 'Weeks of gestation unspecified'),
];

/// Typed and validated codes, kept separate so the editor can prevent a
/// free-text typo being mistaken for a coded diagnosis.
class IcdLookup {
  static final Set<String> validCodes = {
    for (final entry in kIcd10Catalog) entry.code,
  };

  static String normalized(String input) =>
      input.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');

  static List<IcdCode> search(String query) {
    final q = normalized(query).replaceAll('.', '');
    if (q.isEmpty) return kIcd10Catalog;
    final labelQuery = q.toLowerCase();
    final prefix = kIcd10Catalog.where(
      (c) => c.code.replaceAll('.', '').startsWith(q),
    );
    final contains = kIcd10Catalog.where(
      (c) =>
          !c.code.replaceAll('.', '').startsWith(q) &&
          c.label.toLowerCase().contains(labelQuery),
    );
    return [...prefix, ...contains];
  }

  static bool isValid(String code) => validCodes.contains(normalized(code));

  /// For an ICD family code such as I10, offer matching leaf rows only; never
  /// silently replace an unknown typed code with a suggestion.
  static IcdCode? exact(String code) {
    final normalizedCode = normalized(code);
    for (final c in kIcd10Catalog) {
      if (c.code == normalizedCode) return c;
    }
    return null;
  }
}
