import '../finance/model.dart';
import '../finance/taxonomy.dart';

/// Daily work & study spending routines captured in the profile guide (RF-08).
/// Focused on real recurring expenses rather than narrow job titles.
enum ProfileOccupation {
  remoteWork(
    'Home office / trabalho no computador',
    'Internet estável e equipamentos de informática viram ferramentas essenciais.',
  ),
  workVehicle(
    'Uso veículo para trabalhar',
    'Combustível entra como custo direto de trabalho (app, entregas ou visitas).',
  ),
  studiesAndCourses(
    'Estudos, cursos ou livros',
    'Livros, apostilas e materiais de estudo entram como essenciais.',
  ),
  mealsAtWork(
    'Almoço ou café fora no expediente',
    'Refeições fora em dias úteis entram como parte importante da rotina.',
  ),
  noWorkExpenses(
    'Não tenho gastos de trabalho',
    'Mantém internet, equipamentos, livros e combustível na classificação padrão.',
  );

  const ProfileOccupation(this.label, this.description);

  final String label;
  final String description;
}

/// Recurring household and everyday routine expenses captured in the profile
/// guide (RF-08).
enum HomeTrait {
  familyGroceries(
    'Compras de casa e família',
    'Supermercado e manutenção do lar ganham prioridade no mês.',
  ),
  quickSoloMeals(
    'Moro só / compras rápidas do dia a dia',
    'Padaria e compras menores de rotina ganham peso de gasto importante.',
  ),
  continuousHealth(
    'Farmácia e saúde frequentes',
    'Filhos, dependentes ou cuidados contínuos — farmácia vira prioridade.',
  ),
  petsCare(
    'Gastos com pets',
    'Ração, pet shop e cuidados veterinários entram como essenciais.',
  ),
  gymAndWellness(
    'Academia ou atividade física fixa',
    'Mensalidade de academia ou esportes entra como parte importante da rotina.',
  );

  const HomeTrait(this.label, this.description);

  final String label;
  final String description;
}

/// Monthly mobility spending patterns captured in the profile guide (RF-08).
enum TransportMode {
  ownVehicle(
    'Combustível / veículo próprio',
    'Abastecimento e manutenção entram como essenciais para o dia a dia.',
  ),
  rideshareApps(
    'Apps de corrida na rotina',
    'Corridas por aplicativo (Uber/99) entram como transporte essencial.',
  ),
  publicTransit(
    'Transporte público',
    'Ônibus ou metrô no dia a dia — abastecimento eventual fica como flexível.',
  ),
  noTransportSpend(
    'Não gasto com transporte',
    'Home office, a pé ou de bike — corridas pontuais por app ficam como flexíveis.',
  );

  const TransportMode(this.label, this.description);

  final String label;
  final String description;
}

/// Multi-select answers from the profile guide (RF-08).
class ProfileAnswers {
  const ProfileAnswers({
    this.occupations = const {},
    this.homeTraits = const {},
    this.transportModes = const {},
  });

  final Set<ProfileOccupation> occupations;
  final Set<HomeTrait> homeTraits;
  final Set<TransportMode> transportModes;

  bool get isEmpty =>
      occupations.isEmpty && homeTraits.isEmpty && transportModes.isEmpty;

  ProfileAnswers copyWith({
    Set<ProfileOccupation>? occupations,
    Set<HomeTrait>? homeTraits,
    Set<TransportMode>? transportModes,
  }) => ProfileAnswers(
    occupations: occupations ?? this.occupations,
    homeTraits: homeTraits ?? this.homeTraits,
    transportModes: transportModes ?? this.transportModes,
  );
}

/// Generates concrete, judgment-free profile rules with pt-BR explanations
/// from the user's daily spending-routine answers (RF-08).
List<UserRule> buildRulesFromProfile(ProfileAnswers answers) {
  final candidates = <UserRule>[];

  for (final occ in answers.occupations) {
    switch (occ) {
      case ProfileOccupation.remoteWork:
        candidates.addAll(const [
          UserRule(
            id: 'profile-remote-internet',
            merchantKey: 'internet fibra lar',
            name: 'Internet Fibra Lar · Home office',
            explanation:
                'Internet estável é ferramenta essencial para quem trabalha ou estuda no computador.',
            essentiality: Essentiality.essential,
            layer: RuleLayer.profile,
          ),
          UserRule(
            id: 'profile-remote-equipment',
            merchantKey: 'notebook loja byte',
            name: 'Notebook Loja Byte · Home office',
            explanation:
                'Equipamentos de informática contam como instrumento de trabalho.',
            essentiality: Essentiality.essential,
            layer: RuleLayer.profile,
          ),
        ]);
      case ProfileOccupation.workVehicle:
        candidates.add(
          const UserRule(
            id: 'profile-work-fuel',
            merchantKey: 'posto estrada real',
            name: 'Posto Estrada Real · Veículo de trabalho',
            explanation:
                'Combustível é custo direto de trabalho para quem usa veículo na rotina profissional.',
            essentiality: Essentiality.essential,
            layer: RuleLayer.profile,
          ),
        );
      case ProfileOccupation.studiesAndCourses:
        candidates.add(
          const UserRule(
            id: 'profile-study-books',
            merchantKey: 'livraria pagina virada',
            name: 'Livraria Página Virada · Estudos e cursos',
            explanation:
                'Livros e materiais de estudo são essenciais durante a formação.',
            essentiality: Essentiality.essential,
            layer: RuleLayer.profile,
          ),
        );
      case ProfileOccupation.mealsAtWork:
        candidates.add(
          const UserRule(
            id: 'profile-work-meals',
            merchantKey: 'restaurante sabor da serra',
            name: 'Restaurante Sabor da Serra · Expediente',
            explanation:
                'Refeições fora em dias de trabalho fazem parte da rotina, não só de lazer.',
            essentiality: Essentiality.important,
            layer: RuleLayer.profile,
          ),
        );
      case ProfileOccupation.noWorkExpenses:
        break;
    }
  }

  for (final trait in answers.homeTraits) {
    switch (trait) {
      case HomeTrait.familyGroceries:
        candidates.addAll(const [
          UserRule(
            id: 'profile-home-market',
            merchantKey: 'supermercado bom preco',
            name: 'Supermercado Bom Preço · Casa e família',
            explanation: 'Compras de mercado abastecem a rotina da casa inteira.',
            essentiality: Essentiality.essential,
            layer: RuleLayer.profile,
          ),
          UserRule(
            id: 'profile-home-maintenance',
            merchantKey: 'loja tudo pra casa',
            name: 'Loja Tudo pra Casa · Casa e família',
            explanation:
                'Itens de manutenção e organização apoiam o cuidado da casa.',
            essentiality: Essentiality.important,
            layer: RuleLayer.profile,
          ),
        ]);
      case HomeTrait.quickSoloMeals:
        candidates.add(
          const UserRule(
            id: 'profile-solo-bakery',
            merchantKey: 'padaria pao de ontem',
            name: 'Padaria Pão de Ontem · Compras rápidas',
            explanation:
                'Compras rápidas de padaria facilitam a rotina de quem mora só.',
            essentiality: Essentiality.important,
            layer: RuleLayer.profile,
          ),
        );
      case HomeTrait.continuousHealth:
        candidates.add(
          const UserRule(
            id: 'profile-health-pharmacy',
            merchantKey: 'farmacia vida plena',
            name: 'Farmácia Vida Plena · Saúde frequente',
            explanation:
                'Gastos de farmácia têm prioridade constante na rotina da casa.',
            essentiality: Essentiality.essential,
            layer: RuleLayer.profile,
          ),
        );
      case HomeTrait.petsCare:
        candidates.add(
          const UserRule(
            id: 'profile-pets-care',
            merchantKey: 'pet',
            name: 'Cuidados com pets · Pets',
            explanation:
                'Ração e cuidados veterinários entram como essenciais para quem tem pets.',
            essentiality: Essentiality.essential,
            layer: RuleLayer.profile,
          ),
        );
      case HomeTrait.gymAndWellness:
        candidates.add(
          const UserRule(
            id: 'profile-routine-gym',
            merchantKey: 'academia movimento',
            name: 'Academia Movimento · Rotina de saúde',
            explanation:
                'Atividade física fixa faz parte dos cuidados da sua rotina semanal.',
            essentiality: Essentiality.important,
            layer: RuleLayer.profile,
          ),
        );
    }
  }

  for (final mode in answers.transportModes) {
    switch (mode) {
      case TransportMode.ownVehicle:
        candidates.add(
          const UserRule(
            id: 'profile-vehicle-fuel',
            merchantKey: 'posto estrada real',
            name: 'Posto Estrada Real · Veículo próprio',
            explanation:
                'Combustível mantém o deslocamento diário funcionando.',
            essentiality: Essentiality.essential,
            layer: RuleLayer.profile,
          ),
        );
      case TransportMode.rideshareApps:
        candidates.add(
          const UserRule(
            id: 'profile-rideshare-daily',
            merchantKey: 'corrida de app',
            name: 'Corrida de app · Apps na rotina',
            explanation:
                'Corridas por aplicativo são o meio principal do seu deslocamento.',
            essentiality: Essentiality.essential,
            layer: RuleLayer.profile,
          ),
        );
      case TransportMode.publicTransit:
        candidates.add(
          const UserRule(
            id: 'profile-transit-fuel',
            merchantKey: 'posto estrada real',
            name: 'Posto Estrada Real · Transporte público',
            explanation:
                'Abastecimento eventual fica como flexível para quem usa transporte público.',
            essentiality: Essentiality.flexible,
            layer: RuleLayer.profile,
          ),
        );
      case TransportMode.noTransportSpend:
        candidates.add(
          const UserRule(
            id: 'profile-no-transport-rideshare',
            merchantKey: 'corrida de app',
            name: 'Corrida de app · Sem gasto fixo de transporte',
            explanation:
                'Sem gasto recorrente de transporte na rotina, corridas pontuais por app ficam como flexíveis.',
            essentiality: Essentiality.flexible,
            layer: RuleLayer.profile,
          ),
        );
    }
  }

  // Deduplicate by merchantKey, favoring the higher essentiality level
  // (essential < important < flexible) so conflicting traits resolve calmly.
  final byKey = <String, UserRule>{};
  for (final rule in candidates) {
    final existing = byKey[rule.merchantKey];
    if (existing == null) {
      byKey[rule.merchantKey] = rule;
    } else {
      final existingRank = existing.essentiality?.index ?? 99;
      final candidateRank = rule.essentiality?.index ?? 99;
      if (candidateRank < existingRank) {
        byKey[rule.merchantKey] = rule;
      }
    }
  }
  return byKey.values.toList(growable: false);
}
