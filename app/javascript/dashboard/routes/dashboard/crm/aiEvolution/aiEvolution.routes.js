export const AI_EVOLUTION_ROUTE = 'crm_ai_evolution';

export const routes = [
  {
    path: 'crm/ai-evolution',
    name: AI_EVOLUTION_ROUTE,
    meta: { permissions: ['administrator'] },
    component: () => import('./CrmAiEvolutionPage.vue'),
  },
];
