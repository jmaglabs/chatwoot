import { isGooglePost, shownOnGoogle } from '../googlePost';

describe('googlePost', () => {
  const google = { network: 'google' };
  const facebook = { network: 'facebook' };

  it.each([
    ['only for Google', {}, [google], true],
    [
      'for Google and Facebook',
      { topic: 'standard' },
      [google, facebook],
      false,
    ],
    ['an event left without the profile', { topic: 'event' }, [], true],
    ['a draft of the page of Google', { topic: 'standard' }, [], true],
    ['a draft without network', {}, [], false],
    ['a story, that has nothing of Google', undefined, [facebook], false],
  ])('tells the editor of %s', (_, post, targets, expected) => {
    expect(isGooglePost({ google_post: post, targets })).toBe(expected);
  });

  it('keeps out what the kind of the post does not have', () => {
    const post = {
      title: 'Festa',
      coupon: 'X',
      action: 'book',
      action_url: 'u',
    };
    expect(shownOnGoogle({ ...post, topic: 'standard' })).toEqual({
      topic: 'standard',
      action: 'book',
      action_url: 'u',
    });
    expect(shownOnGoogle({ ...post, topic: 'event' }).title).toBe('Festa');
    const offer = shownOnGoogle({ ...post, topic: 'offer' }, 'link');
    expect(offer).toMatchObject({ title: 'Festa', coupon: 'X' });
    expect(offer.action).toBeUndefined();
  });

  it('uses the link of the post only without a chosen button', () => {
    expect(shownOnGoogle({}, 'link')).toMatchObject({
      action: 'learn_more',
      action_url: 'link',
    });
    expect(shownOnGoogle({ action: 'shop' }, 'link').action_url).toBe('');
    expect(shownOnGoogle({ action: 'call', action_url: 'u' }).action_url).toBe(
      ''
    );
  });
});
