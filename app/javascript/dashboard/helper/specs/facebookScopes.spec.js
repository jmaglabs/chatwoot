import { buildFacebookLoginScopes } from '../facebookScopes';

describe('buildFacebookLoginScopes', () => {
  const extras = ['pages_read_user_content', 'pages_manage_posts'];

  it('does not ask for comments nor posts by itself', () => {
    const scopes = buildFacebookLoginScopes().split(',');
    expect(scopes).toContain('pages_messaging');
    extras.forEach(scope => expect(scopes).not.toContain(scope));
  });

  it('asks for both at once', () => {
    expect(
      buildFacebookLoginScopes({
        includeCommentScopes: true,
        includePostScopes: true,
      }).split(',')
    ).toEqual(expect.arrayContaining(extras));
  });
});
