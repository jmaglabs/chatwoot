<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import MethodBadge from './MethodBadge.vue';
import { search } from '../helpers/openapi';

const props = defineProps({
  guides: { type: Array, required: true },
  menu: { type: Array, required: true },
  operations: { type: Array, required: true },
  current: { type: Object, required: true },
});

const emit = defineEmits(['navigate']);
const MAX_RESULTS = 40;

const { t } = useI18n();
const query = ref('');
const input = ref(null);
const opened = ref(new Set());

const results = computed(() =>
  search(props.operations, query.value).slice(0, MAX_RESULTS)
);
const currentSubject = computed(
  () =>
    props.menu
      .flatMap(({ subjects }) => subjects)
      .find(
        ({ slug, operations }) =>
          (props.current.kind === 'assunto' && slug === props.current.id) ||
          (props.current.kind === 'rota' &&
            operations.some(({ id }) => id === props.current.id))
      )?.slug
);

watch(
  currentSubject,
  slug => {
    if (slug) opened.value = new Set(opened.value).add(slug);
  },
  { immediate: true }
);

const toggle = slug => {
  const next = new Set(opened.value);
  if (!next.delete(slug)) next.add(slug);
  opened.value = next;
};

const isCurrent = (kind, id) =>
  props.current.kind === kind && props.current.id === id;

const openFirst = () => {
  if (!results.value.length) return;
  window.location.hash = `#/rota/${results.value[0].id}`;
  emit('navigate');
};

const focusSearch = () => {
  input.value?.focus();
  input.value?.select();
};

defineExpose({ focusSearch });
</script>

<template>
  <nav
    class="flex flex-col min-h-0"
    :aria-label="t('API_REFERENCE.SUBJECTS')"
    data-testid="api-menu"
  >
    <div class="relative px-4 pt-4 pb-3 shrink-0">
      <span
        class="absolute -translate-y-1/2 pointer-events-none top-[calc(50%+2px)] start-7 size-4 text-n-slate-10 i-lucide-search"
      />
      <input
        ref="input"
        v-model="query"
        type="search"
        autocomplete="off"
        class="w-full h-9 ps-9 pe-3 text-sm rounded-lg border-0 outline outline-1 outline-n-weak bg-n-alpha-black2 text-n-slate-12 placeholder:text-n-slate-10 focus:outline-n-brand"
        :placeholder="t('API_REFERENCE.SEARCH')"
        :aria-label="t('API_REFERENCE.SEARCH')"
        data-testid="api-search"
        @keydown.enter.prevent="openFirst"
        @keydown.esc="query = ''"
      />
    </div>

    <div class="flex-1 min-h-0 px-2 pb-8 overflow-y-auto">
      <template v-if="query.trim()">
        <p class="px-2 mt-1 mb-2 text-xs font-medium text-n-slate-11">
          {{
            results.length
              ? t('API_REFERENCE.SEARCH_RESULTS')
              : t('API_REFERENCE.SEARCH_EMPTY', { query: query.trim() })
          }}
        </p>
        <ul class="p-0 m-0 list-none" data-testid="api-search-results">
          <li v-for="operation in results" :key="operation.id">
            <a
              :href="`#/rota/${operation.id}`"
              class="flex items-start gap-2 px-2 py-2 no-underline rounded-lg hover:bg-n-alpha-2"
              @click="emit('navigate')"
            >
              <MethodBadge :method="operation.method" />
              <span class="min-w-0">
                <span class="block text-sm text-n-slate-12">
                  {{ operation.summary }}
                </span>
                <span class="block text-xs text-n-slate-11">
                  {{ operation.tag }}
                </span>
              </span>
            </a>
          </li>
        </ul>
      </template>

      <template v-else>
        <h2 class="px-2 mt-1 mb-1 text-xs font-medium text-n-slate-10">
          {{ t('API_REFERENCE.GUIDES') }}
        </h2>
        <ul class="p-0 m-0 mb-5 list-none">
          <li v-for="guide in guides" :key="guide.slug">
            <a
              :href="`#/guia/${guide.slug}`"
              class="block px-2 py-1.5 text-sm no-underline rounded-lg"
              :class="
                isCurrent('guia', guide.slug)
                  ? 'bg-n-alpha-2 text-n-slate-12 font-medium'
                  : 'text-n-slate-11 hover:bg-n-alpha-1 hover:text-n-slate-12'
              "
              :aria-current="isCurrent('guia', guide.slug) ? 'page' : undefined"
              @click="emit('navigate')"
            >
              {{ guide.title }}
            </a>
          </li>
        </ul>

        <section v-for="group in menu" :key="group.name" class="mb-5">
          <h2 class="px-2 m-0 mb-1 text-xs font-medium text-n-slate-10">
            {{ group.name }}
          </h2>
          <ul class="p-0 m-0 list-none">
            <li v-for="subject in group.subjects" :key="subject.slug">
              <button
                type="button"
                class="flex items-center w-full gap-1.5 px-2 py-1.5 text-sm rounded-lg text-start hover:bg-n-alpha-1"
                :class="
                  currentSubject === subject.slug
                    ? 'text-n-slate-12 font-medium'
                    : 'text-n-slate-11'
                "
                :aria-expanded="opened.has(subject.slug)"
                @click="toggle(subject.slug)"
              >
                <span
                  class="transition-transform size-3.5 shrink-0 i-lucide-chevron-right"
                  :class="opened.has(subject.slug) && 'rotate-90'"
                />
                <span class="flex-1 min-w-0">{{ subject.name }}</span>
                <span
                  v-if="subject.operations.some(({ isNew }) => isNew)"
                  class="px-1.5 text-[11px] font-medium rounded bg-n-blue-3 text-n-blue-11"
                >
                  {{ t('API_REFERENCE.NEW') }}
                </span>
              </button>
              <ul
                v-if="opened.has(subject.slug)"
                class="p-0 my-1 list-none border-s ms-3.5 border-n-weak"
              >
                <li>
                  <a
                    :href="`#/assunto/${subject.slug}`"
                    class="block py-1.5 ps-3 pe-2 text-[13px] no-underline rounded-e-lg"
                    :class="
                      isCurrent('assunto', subject.slug)
                        ? 'bg-n-alpha-2 text-n-slate-12 font-medium'
                        : 'text-n-slate-11 hover:bg-n-alpha-1 hover:text-n-slate-12'
                    "
                    @click="emit('navigate')"
                  >
                    {{ t('API_REFERENCE.ALL_ROUTES') }}
                  </a>
                </li>
                <li v-for="operation in subject.operations" :key="operation.id">
                  <a
                    :href="`#/rota/${operation.id}`"
                    class="block py-1.5 ps-3 pe-2 text-[13px] no-underline rounded-e-lg"
                    :class="
                      isCurrent('rota', operation.id)
                        ? 'bg-n-alpha-2 text-n-slate-12 font-medium'
                        : 'text-n-slate-11 hover:bg-n-alpha-1 hover:text-n-slate-12'
                    "
                    :aria-current="
                      isCurrent('rota', operation.id) ? 'page' : undefined
                    "
                    @click="emit('navigate')"
                  >
                    {{ operation.summary }}
                  </a>
                </li>
              </ul>
            </li>
          </ul>
        </section>
      </template>
    </div>
  </nav>
</template>
