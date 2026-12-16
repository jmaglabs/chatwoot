import auditRoutes from '../audit.routes';

vi.mock('../../SettingsWrapper.vue', () => ({ default: {} }));
vi.mock('../Index.vue', () => ({ default: {} }));

describe('audit log routes', () => {
  const listRoute = auditRoutes.routes[0].children.find(
    route => route.name === 'auditlogs_list'
  );

  it('is available to administrators on this installation', () => {
    expect(listRoute.meta.permissions).toEqual(['administrator']);
  });

  it('is not gated by plan or installation type', () => {
    expect(listRoute.meta.featureFlag).toBeUndefined();
    expect(listRoute.meta.installationTypes).toBeUndefined();
  });
});
