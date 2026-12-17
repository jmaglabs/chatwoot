import { explainMetaError, metaErrorKind, parseMetaPath } from '../metaErrors';

describe('Meta validation errors in plain language', () => {
  it('reads page, item and field from the pointer path', () => {
    expect(parseMetaPath('screens[1].layout.children[2].label')).toEqual({
      page: 2,
      item: 3,
      property: 'LABEL',
    });
    expect(
      parseMetaPath('screens[0].layout.children[1].data-source[3].title')
    ).toEqual({ page: 1, item: 2, property: 'OPTIONS' });
    expect(parseMetaPath('screens[0].layout.children[0]')).toEqual({
      page: 1,
      item: 1,
      property: null,
    });
    expect(parseMetaPath('screens[0].title')).toEqual({
      page: 1,
      item: null,
      property: 'TITLE',
    });
    expect(parseMetaPath('version')).toBeNull();
    expect(parseMetaPath(undefined)).toBeNull();
  });

  it('sorts the error into a kind a person understands', () => {
    expect(
      metaErrorKind({ message: 'Text exceeds the maximum of 20 characters.' })
    ).toBe('TOO_LONG');
    expect(metaErrorKind({ message: 'Too many components in screen.' })).toBe(
      'TOO_MANY'
    );
    expect(
      metaErrorKind({
        message: 'The screen exceeds the maximum number of components (50).',
      })
    ).toBe('TOO_MANY');
    expect(
      metaErrorKind({ error: 'MISSING_REQUIRED_PROPERTY', message: 'x' })
    ).toBe('REQUIRED');
    expect(metaErrorKind({ message: 'Duplicate id "a" found.' })).toBe(
      'DUPLICATE'
    );
    expect(
      metaErrorKind({ error: 'INVALID_PROPERTY_VALUE', message: 'Bad value' })
    ).toBe('INVALID');
    expect(metaErrorKind({ message: 'Something else' })).toBe('GENERIC');
    expect(metaErrorKind(null)).toBe('GENERIC');
  });

  it('names the page by its saved title', () => {
    const error = {
      error: 'INVALID_PROPERTY_VALUE',
      message: "Invalid value found for property 'label'.",
      line_start: 9,
      pointers: [
        { line_start: 9, path: 'screens[1].layout.children[0].label' },
      ],
    };
    expect(
      explainMetaError(error, [
        { id: 'TELA_A', title: 'Dados' },
        { id: 'TELA_B', title: 'Contato' },
      ])
    ).toEqual({
      kind: 'INVALID',
      page: 2,
      pageTitle: 'Contato',
      item: 1,
      property: 'LABEL',
    });
    expect(explainMetaError({ message: 'Broken JSON' })).toEqual({
      kind: 'GENERIC',
      page: null,
      pageTitle: '',
      item: null,
      property: null,
    });
  });
});
