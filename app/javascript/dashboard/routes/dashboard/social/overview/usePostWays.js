// The way to the posts made here. "Publicações" belongs to Instagram and to
// the pages of Facebook; an account that only has Google Business posts from
// the page of Google, which keeps the same lists. So each way falls back to
// that page for who cannot open the first one.
import { useRouteAccess } from 'dashboard/composables/useRouteAccess';
import { GOOGLE_POSTS_ROUTES } from '../../googleBusiness/googleBusiness.routes';
import { SOCIAL_ROUTES } from '../social.routes';

const GOOGLE = 'google';

export function usePostWays() {
  const { wayTo } = useRouteAccess();

  // The posts, on one of their lists when asked: 'failed' or 'scheduled'.
  const postsOf = view => {
    const query = view ? { view } : {};
    return (
      wayTo(SOCIAL_ROUTES.POSTS, query) ||
      wayTo(GOOGLE_POSTS_ROUTES.LIST, query)
    );
  };

  const newPost = () =>
    wayTo(SOCIAL_ROUTES.NEW_POST) || wayTo(GOOGLE_POSTS_ROUTES.NEW);

  // What goes only to Google has an editor of its own, as in the lists.
  const editorOf = ({ id, kind, networks = [] }) => {
    const params = { publicationId: id };
    if (kind === 'story') return wayTo(SOCIAL_ROUTES.EDIT_STORY, {}, params);
    const isOfGoogle =
      networks.length > 0 && networks.every(network => network === GOOGLE);
    return wayTo(
      isOfGoogle ? GOOGLE_POSTS_ROUTES.EDIT : SOCIAL_ROUTES.EDIT_POST,
      {},
      params
    );
  };

  return { postsOf, newPost, editorOf };
}
