export const FACEBOOK_PAGE_SCOPES = [
  'pages_manage_metadata',
  'business_management',
  'pages_messaging',
  'pages_show_list',
  'pages_read_engagement',
];

export const INSTAGRAM_SCOPES = [
  'instagram_basic',
  'instagram_manage_messages',
];

// Asked only from the page of the comments: Meta refuses the whole login when
// the app does not have one of the scopes, and the messages do not need them.
export const COMMENT_SCOPES = [
  'pages_read_user_content',
  'pages_manage_engagement',
];

// Asked only from the page that makes posts, for the same reason.
export const POST_SCOPES = ['pages_manage_posts'];

export const buildFacebookLoginScopes = ({
  includeInstagramScopes = false,
  includeCommentScopes = false,
  includePostScopes = false,
} = {}) => {
  const scopes = [...FACEBOOK_PAGE_SCOPES];
  if (includeInstagramScopes) {
    scopes.push(...INSTAGRAM_SCOPES);
  }
  if (includeCommentScopes) {
    scopes.push(...COMMENT_SCOPES);
  }
  if (includePostScopes) {
    scopes.push(...POST_SCOPES);
  }
  return scopes.join(',');
};
