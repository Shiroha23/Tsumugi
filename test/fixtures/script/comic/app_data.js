const comic = { id: '/book/1', title: '  Example Comic  ', cover: '/covers/1.png' };
const author = { page: 'author', params: { id: 42, extra: 'ignored' }, title: 'Example Author' };

export async function appData(key, ctx) {
  switch (key) {
    case 'home.banner':
      return { items: [
        { image: 'javascript:alert(1)' },
        { image: '/covers/banner.png', imageHeaders: { 'X-Override': 'banner' } },
        ...Array.from({ length: 12 }, (_, i) => '/covers/banner-' + i + '.png'),
      ] };
    case 'home.links':
      return { items: [
        { title: ' ', link: author },
        { title: 'Example Author', link: author },
        { title: 'Missing page', link: { page: 'unknown' } },
        ...Array.from({ length: 51 }, (_, i) => ({ title: 'Link ' + i, link: author })),
      ] };
    case 'home.new':
      return { items: [null, { id: '/invalid' }, ...Array(12).fill(comic)] };
    case 'browse.tags':
      return [
        null,
        { name: '  All  ', value: '', children: [
          { name: 'Second', value: 'second', children: [
            { name: 'Third', value: 'third', children: [{ name: 'Fourth', value: 'fourth' }] },
          ] },
        ] },
        ...Array.from({ length: 305 }, (_, i) => ({ name: 'Tag ' + i, value: 'tag-' + i })),
      ];
    case 'browse':
      return { items: [
        { ...comic, title: JSON.stringify(ctx), coverHeaders: { 'X-Override': 'cover' }, link: author },
        { ...comic, title: 'x'.repeat(205), link: { page: 'author', params: { id: 'x'.repeat(1025) } } },
      ], hasMore: true };
    case 'bad.items':
      return { items: {} };
    case 'bad.options':
      return { items: [] };
    case 'wait':
      await tsumugi.ui.openWebView('/login');
      return { items: [comic] };
    default:
      throw { code: 'E_UNSUPPORTED' };
  }
}

export async function detail(id) {
  return { id, title: comic.title, links: Array.from({ length: 21 }, () => ({
    title: 'Example Author', link: author,
  })) };
}

export async function search(keyword) {
  return { items: [{ ...comic, title: keyword }] };
}
