<script setup>
import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  provide,
  ref,
  shallowRef,
  watch,
} from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import MarkdownText from './components/MarkdownText.vue';
import OperationView from './components/OperationView.vue';
import SideMenu from './components/SideMenu.vue';
import SubjectView from './components/SubjectView.vue';
import { menuOf, operationsOf } from './helpers/openapi';

const props = defineProps({
  config: { type: Object, required: true },
});

const THEME_KEY = 'api_reference_theme';

const { t } = useI18n();
const { LOGO, LOGO_DARK } = window.globalConfig || {};

// What people type to test a route lives here, only while the page is open.
provide('token', ref(''));
provide('accountId', ref(''));
provide('sampleLanguage', ref('bash'));

const doc = shallowRef(null);
const hasError = ref(false);
const hash = ref(window.location.hash);
const isMenuOpen = ref(false);
const sideMenu = ref(null);
const content = ref(null);

const operations = computed(() => (doc.value ? operationsOf(doc.value) : []));
const menu = computed(() =>
  doc.value ? menuOf(doc.value, operations.value) : []
);
const guides = computed(() => doc.value?.['x-guides'] || []);
// The samples use the address people should call; the test calls the server of this page.
const sampleBase = computed(() => doc.value?.servers?.[0]?.url || '');
const ordered = computed(() =>
  menu.value.flatMap(({ subjects }) =>
    subjects.flatMap(subject => subject.operations)
  )
);

const current = computed(() => {
  const [, kind, id] = hash.value.match(/^#\/(\w+)\/(.+)$/) || [];
  if (kind) return { kind, id: decodeURIComponent(id) };
  return { kind: 'guia', id: guides.value[0]?.slug };
});
const guide = computed(
  () =>
    current.value.kind === 'guia' &&
    guides.value.find(({ slug }) => slug === current.value.id)
);
const subject = computed(
  () =>
    current.value.kind === 'assunto' &&
    menu.value
      .flatMap(({ subjects }) => subjects)
      .find(({ slug }) => slug === current.value.id)
);
const operation = computed(
  () =>
    current.value.kind === 'rota' &&
    operations.value.find(({ id }) => id === current.value.id)
);
const neighbours = computed(() => {
  const index = ordered.value.findIndex(({ id }) => id === operation.value?.id);
  if (index < 0) return [];
  return [
    { key: 'PREVIOUS', operation: ordered.value[index - 1] },
    { key: 'NEXT', operation: ordered.value[index + 1] },
  ].filter(item => item.operation);
});

const systemTheme = () =>
  window.matchMedia('(prefers-color-scheme: dark)').matches;
const savedTheme = () => {
  try {
    return localStorage.getItem(THEME_KEY);
  } catch {
    return null;
  }
};
const isDark = ref(savedTheme() ? savedTheme() === 'dark' : systemTheme());
watch(
  isDark,
  dark => {
    document.documentElement.classList.toggle('dark', dark);
    document.documentElement.style.colorScheme = dark ? 'dark' : 'light';
  },
  { immediate: true }
);
const toggleTheme = () => {
  isDark.value = !isDark.value;
  try {
    localStorage.setItem(THEME_KEY, isDark.value ? 'dark' : 'light');
  } catch {
    // Without storage the choice lasts while the page is open.
  }
};

const onHashChange = async () => {
  hash.value = window.location.hash;
  await nextTick();
  window.scrollTo(0, 0);
  content.value?.focus({ preventScroll: true });
};
const onKeydown = async event => {
  if (event.key === 'Escape') isMenuOpen.value = false;
  if (!(event.ctrlKey || event.metaKey) || event.key.toLowerCase() !== 'k')
    return;
  event.preventDefault();
  isMenuOpen.value = true;
  await nextTick();
  sideMenu.value?.focusSearch();
};

watch([operation, subject, guide], () => {
  const name =
    operation.value?.summary || subject.value?.name || guide.value?.title;
  document.title = [name, t('API_REFERENCE.TITLE'), props.config.brand]
    .filter(Boolean)
    .join(' | ');
});

onMounted(async () => {
  window.addEventListener('hashchange', onHashChange);
  window.addEventListener('keydown', onKeydown);
  try {
    const response = await fetch(props.config.documentUrl, {
      credentials: 'omit',
    });
    if (!response.ok) throw new Error(response.statusText);
    doc.value = await response.json();
  } catch {
    hasError.value = true;
  }
});
onBeforeUnmount(() => {
  window.removeEventListener('hashchange', onHashChange);
  window.removeEventListener('keydown', onKeydown);
});

const { origin } = window.location;
</script>

<template>
  <div class="min-h-screen bg-n-background text-n-slate-12">
    <header
      class="sticky top-0 z-30 flex items-center gap-3 px-4 border-b h-14 border-n-weak bg-n-background"
    >
      <Button
        class="lg:!hidden -ms-2"
        type="button"
        ghost
        slate
        :icon="isMenuOpen ? 'i-lucide-x' : 'i-lucide-menu'"
        :aria-label="
          isMenuOpen ? t('API_REFERENCE.CLOSE_MENU') : t('API_REFERENCE.MENU')
        "
        :aria-expanded="isMenuOpen"
        data-testid="api-menu-toggle"
        @click="isMenuOpen = !isMenuOpen"
      />
      <a
        href="#/"
        class="flex items-center min-w-0 gap-3 no-underline text-n-slate-12"
      >
        <img
          v-if="LOGO"
          :src="(isDark && LOGO_DARK) || LOGO"
          :alt="config.brand"
          class="hidden w-auto max-w-40 h-7 sm:block"
        />
        <span class="text-sm font-medium truncate">
          {{ t('API_REFERENCE.TITLE') }}
        </span>
      </a>
      <div class="flex items-center gap-1 ms-auto shrink-0">
        <a
          :href="`${config.documentUrl}?download=1`"
          class="flex items-center gap-1.5 px-2.5 h-8 text-sm font-medium no-underline rounded-lg text-n-slate-12 hover:bg-n-alpha-2"
          :aria-label="t('API_REFERENCE.DOWNLOAD')"
          data-testid="api-download"
        >
          <span class="i-lucide-download size-4" />
          <span class="hidden sm:inline">
            {{ t('API_REFERENCE.DOWNLOAD') }}
          </span>
        </a>
        <Button
          type="button"
          ghost
          slate
          sm
          :icon="isDark ? 'i-lucide-sun' : 'i-lucide-moon'"
          :aria-label="
            isDark
              ? t('API_REFERENCE.LIGHT_THEME')
              : t('API_REFERENCE.DARK_THEME')
          "
          data-testid="api-theme"
          @click="toggleTheme"
        />
      </div>
    </header>

    <div v-if="doc" class="flex">
      <SideMenu
        ref="sideMenu"
        class="fixed bottom-0 z-20 w-full border-e top-14 start-0 border-n-weak bg-n-background sm:w-80 lg:flex lg:w-72"
        :class="!isMenuOpen && 'max-lg:hidden'"
        :guides="guides"
        :menu="menu"
        :operations="operations"
        :current="current"
        @navigate="isMenuOpen = false"
      />
      <main
        ref="content"
        tabindex="-1"
        class="flex-1 min-w-0 px-4 py-6 outline-none sm:px-8 sm:py-8 lg:ms-72"
      >
        <div class="mx-auto max-w-6xl">
          <template v-if="operation">
            <OperationView
              :doc="doc"
              :operation="operation"
              :base="sampleBase"
              :test-base="origin"
            />
            <div class="flex flex-wrap justify-between gap-3 mt-10">
              <a
                v-for="item in neighbours"
                :key="item.key"
                :href="`#/rota/${item.operation.id}`"
                class="px-4 py-3 no-underline border rounded-xl min-w-40 border-n-weak hover:bg-n-alpha-1"
                :class="item.key === 'NEXT' && 'ms-auto text-end'"
              >
                <span class="block text-xs text-n-slate-11">
                  {{ t(`API_REFERENCE.${item.key}`) }}
                </span>
                <span class="text-sm font-medium text-n-slate-12">
                  {{ item.operation.summary }}
                </span>
              </a>
            </div>
          </template>
          <SubjectView
            v-else-if="subject"
            :title="subject.name"
            :description="subject.description"
            :operations="subject.operations"
          />
          <article v-else-if="guide" class="max-w-3xl">
            <h1 class="mt-0 mb-4 text-2xl font-semibold text-n-slate-12">
              {{ guide.title }}
            </h1>
            <MarkdownText :text="guide.body" is-guide />
          </article>
          <p v-else class="text-sm text-n-slate-11">
            {{ t('API_REFERENCE.NOT_FOUND') }}
          </p>
        </div>
      </main>
    </div>
    <p
      v-else
      class="p-8 text-sm text-center text-n-slate-11"
      :role="hasError ? 'alert' : 'status'"
    >
      {{
        hasError ? t('API_REFERENCE.LOAD_ERROR') : t('API_REFERENCE.LOADING')
      }}
    </p>
  </div>
</template>

<style lang="scss">
@import 'tailwindcss/base';
@import 'tailwindcss/components';
@import 'tailwindcss/utilities';
@import 'shared/assets/fonts/widget_fonts';
@import 'dashboard/assets/scss/next-colors';

body {
  margin: 0;
  font-family:
    'Inter',
    -apple-system,
    system-ui,
    BlinkMacSystemFont,
    'Segoe UI',
    Roboto,
    'Helvetica Neue',
    Arial,
    sans-serif;
  -webkit-font-smoothing: antialiased;
}

// Text that comes from Markdown, so it has no place for classes.
.api-text {
  color: inherit;

  :where(p, ul, ol, pre, table) {
    @apply my-2;
  }

  > :last-child {
    margin-bottom: 0;
  }

  :not(pre) > code {
    @apply px-1 py-0.5 rounded font-mono text-[0.85em] font-normal bg-n-alpha-2 text-n-slate-12 before:content-none after:content-none;
  }
}

.api-text--guide {
  @apply text-[15px] leading-7 text-n-slate-12;

  h2 {
    @apply mt-8 mb-2 text-lg font-medium;
  }

  :where(p, ul, ol, pre, table) {
    @apply my-4;
  }

  li {
    @apply my-1 ps-0;
    text-indent: 0;
  }

  a {
    @apply text-n-blue-11 underline;
  }

  pre {
    @apply p-4 overflow-auto rounded-xl text-xs leading-5 whitespace-pre bg-[#1c1e24] text-[#e6e7ea];
  }

  pre code {
    @apply p-0 font-mono text-xs before:content-none after:content-none;
    background: none;
    color: inherit;
  }

  :is(ul, ol) {
    @apply ps-6 list-outside;
  }

  table {
    @apply block overflow-x-auto text-sm;
  }

  :is(th, td) {
    @apply px-3 py-2 text-start align-top border-b border-n-weak;
  }
}

:is(.api-code, .api-text pre) {
  :is(.hljs-attr, .hljs-property, .hljs-title) {
    color: #9ecbff;
  }

  .hljs-string {
    color: #a5d6a7;
  }

  :is(.hljs-number, .hljs-literal) {
    color: #ffb870;
  }

  :is(.hljs-keyword, .hljs-built_in) {
    color: #e0a3ff;
  }
}
</style>
