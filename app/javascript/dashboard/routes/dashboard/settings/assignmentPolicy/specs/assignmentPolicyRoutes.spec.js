import assignmentPolicyRoutes from '../assignmentPolicy.routes';
import { FEATURE_FLAGS, PREMIUM_FEATURES } from 'dashboard/featureFlags';

vi.mock('../../SettingsWrapper.vue', () => ({ default: {} }));
vi.mock('../Index.vue', () => ({ default: {} }));
vi.mock('../pages/AgentAssignmentIndexPage.vue', () => ({ default: {} }));
vi.mock('../pages/AgentAssignmentCreatePage.vue', () => ({ default: {} }));
vi.mock('../pages/AgentAssignmentEditPage.vue', () => ({ default: {} }));
vi.mock('../pages/AgentCapacityIndexPage.vue', () => ({ default: {} }));
vi.mock('../pages/AgentCapacityCreatePage.vue', () => ({ default: {} }));
vi.mock('../pages/AgentCapacityEditPage.vue', () => ({ default: {} }));

const flattenRoutes = routes =>
  routes.flatMap(route => [route, ...flattenRoutes(route.children || [])]);

describe('assignmentPolicy routes', () => {
  const routes = flattenRoutes(assignmentPolicyRoutes.routes);
  const capacityRouteNames = [
    'agent_capacity_policy_index',
    'agent_capacity_policy_create',
    'agent_capacity_policy_edit',
  ];

  it('gates agent capacity pages on assignment_v2 (CE)', () => {
    capacityRouteNames.forEach(name => {
      const route = routes.find(r => r.name === name);
      expect(route).toBeDefined();
      expect(route.meta.featureFlag).toBe(FEATURE_FLAGS.ASSIGNMENT_V2);
      expect(route.meta.permissions).toEqual(['administrator']);
    });
  });

  it('does not treat advanced assignment as a premium feature', () => {
    expect(PREMIUM_FEATURES).not.toContain(FEATURE_FLAGS.ADVANCED_ASSIGNMENT);
  });
});
