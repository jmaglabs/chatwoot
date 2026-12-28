<script setup>
import { computed, nextTick, onMounted, ref, toRef, useId } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import {
  useFunctionGetter,
  useMapGetter,
  useStore,
} from 'dashboard/composables/store';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { TEMPLATE_PERMISSIONS } from 'dashboard/constants/permissions';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import { getTemplateKey } from 'dashboard/helper/templateHelper';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import TemplateCard from './TemplateCard.vue';
import { useTemplateUsage } from './useTemplateUsage';
import {
  asksContactInfo,
  isFlowTemplate,
  rankTemplates,
  searchTemplates,
  splitMostUsed,
} from './helpers';

// Search and list of the templates of an inbox, the most used first. The
// parent gives the height; only the list scrolls.
const props = defineProps({
  inboxId: { type: Number, default: undefined },
  requestContactInfoOnly: { type: Boolean, default: false },
  // Only templates with a WhatsApp Flow button (outside the 24-hour window).
  flowOnly: { type: Boolean, default: false },
  // Two cards side by side when there is room.
  wide: { type: Boolean, default: false },
});

const emit = defineEmits(['select']);

const { t } = useI18n();
const store = useStore();
const { can } = usePolicy();
const id = useId();

const query = ref('');
const isRefreshing = ref(false);
const refreshFailed = ref(false);
const searchRef = ref(null);
const listRef = ref(null);

const inboxId = toRef(props, 'inboxId');
const sendableTemplates = useFunctionGetter(
  'inboxes/getFilteredWhatsAppTemplates',
  inboxId
);
const inbox = useFunctionGetter('inboxes/getInbox', inboxId);
const uiFlags = useMapGetter('inboxes/getUIFlags');
const { usage, isLoading: isLoadingUsage } = useTemplateUsage(inboxId);

const templates = computed(() => {
  if (props.flowOnly) return sendableTemplates.value.filter(isFlowTemplate);
  if (props.requestContactInfoOnly) {
    return sendableTemplates.value.filter(asksContactInfo);
  }
  return sendableTemplates.value;
});

// The order never changes under the pointer: the cards wait for the counts.
const isLoading = computed(() =>
  templates.value.length ? isLoadingUsage.value : uiFlags.value.isFetching
);

const isSearching = computed(() => Boolean(query.value.trim()));
const found = computed(() =>
  rankTemplates(searchTemplates(templates.value, query.value), usage.value)
);

const sections = computed(() => {
  const section = (key, items) => ({ key, items });
  if (isSearching.value) return [section('RESULTS', found.value)];

  const { mostUsed, others } = splitMostUsed(found.value);
  return [section('MOST_USED', mostUsed), section('ALL', others)].filter(
    ({ items }) => items.length
  );
});

// Only who may manage templates can ask Meta for them again.
const canRefresh = computed(
  () =>
    inbox.value?.channel_type === INBOX_TYPES.WHATSAPP &&
    can(TEMPLATE_PERMISSIONS)
);

const emptyText = computed(() => {
  if (sendableTemplates.value.length) {
    return t('WHATSAPP_TEMPLATES.PICKER.NO_TEMPLATES_OF_KIND');
  }
  return canRefresh.value
    ? t('WHATSAPP_TEMPLATES.PICKER.NO_TEMPLATES_AVAILABLE')
    : t('WHATSAPP_TEMPLATES.PICKER.NO_TEMPLATES_ASK_ADMIN');
});

const refreshTemplates = async () => {
  isRefreshing.value = true;
  refreshFailed.value = false;
  try {
    await store.dispatch('inboxes/syncTemplates', props.inboxId);
    useAlert(t('WHATSAPP_TEMPLATES.PICKER.REFRESH_SUCCESS'));
  } catch {
    refreshFailed.value = true;
  } finally {
    isRefreshing.value = false;
  }
};

const clearSearch = () => {
  query.value = '';
  searchRef.value?.focus();
};

// --- Keyboard ----------------------------------------------------------------

const cards = () => [
  ...(listRef.value?.querySelectorAll('[data-test-id="template-card"]') || []),
];

// The closest card in the row right above or below.
const cardInNextRow = (list, current, direction) => {
  const from = current.getBoundingClientRect();
  const position = card => {
    const { top, left } = card.getBoundingClientRect();
    return {
      row: (top - from.top) * direction,
      side: Math.abs(left - from.left),
    };
  };
  return list
    .map(card => ({ card, ...position(card) }))
    .filter(({ row }) => row > 1)
    .sort((a, b) => a.row - b.row || a.side - b.side)[0]?.card;
};

const focusFirstCard = () => cards()[0]?.focus();

const onListKeydown = event => {
  // A held Enter chooses once: it may come from the button that brought here.
  if (event.key === 'Enter' && event.repeat) {
    event.preventDefault();
    return;
  }

  const list = cards();
  const current = list.indexOf(document.activeElement);
  if (current < 0) return;

  const targets = {
    ArrowRight: () => list[current + 1],
    ArrowLeft: () => list[current - 1],
    ArrowDown: () => cardInNextRow(list, list[current], 1),
    ArrowUp: () => cardInNextRow(list, list[current], -1) || searchRef.value,
    Home: () => list[0],
    End: () => list.at(-1),
  };
  if (!targets[event.key]) return;

  event.preventDefault();
  targets[event.key]()?.focus();
};

// On a phone the focus would open the keyboard over the list.
onMounted(async () => {
  await nextTick();
  if (window.matchMedia?.('(pointer: fine)').matches) searchRef.value?.focus();
});
</script>

<template>
  <div class="flex flex-col min-h-0 gap-3">
    <div
      class="flex items-center gap-2 px-4 shrink-0"
      :class="{ 'sm:px-6': wide }"
    >
      <div
        class="flex items-center flex-1 min-w-0 h-10 gap-2 px-3 rounded-lg bg-n-alpha-black2 outline outline-1 -outline-offset-1 outline-n-weak hover:outline-n-slate-6 focus-within:outline-n-brand hover:focus-within:outline-n-brand"
      >
        <Icon icon="i-lucide-search" class="shrink-0 size-4 text-n-slate-11" />
        <input
          ref="searchRef"
          v-model="query"
          type="search"
          :placeholder="t('WHATSAPP_TEMPLATES.PICKER.SEARCH_PLACEHOLDER')"
          :aria-label="t('WHATSAPP_TEMPLATES.PICKER.SEARCH_PLACEHOLDER')"
          class="flex-1 w-full min-w-0 h-full !p-0 !m-0 text-sm bg-transparent reset-base !border-0 !outline-none !shadow-none !ring-0 text-n-slate-12 placeholder:text-n-slate-10 [&::-webkit-search-cancel-button]:hidden"
          data-test-id="template-search"
          @keydown.down.prevent="focusFirstCard"
        />
        <Button
          v-if="query"
          ghost
          slate
          xs
          icon="i-lucide-x"
          class="shrink-0"
          :aria-label="t('WHATSAPP_TEMPLATES.PICKER.CLEAR_SEARCH')"
          @click="clearSearch"
        />
      </div>
      <Button
        v-if="canRefresh"
        faded
        slate
        icon="i-lucide-refresh-ccw"
        class="shrink-0"
        :class="{ '[&_span]:animate-spin': isRefreshing }"
        :disabled="isRefreshing"
        :aria-label="t('WHATSAPP_TEMPLATES.PICKER.REFRESH_BUTTON')"
        :title="t('WHATSAPP_TEMPLATES.PICKER.REFRESH_BUTTON')"
        data-test-id="refresh-templates"
        @click="refreshTemplates"
      />
    </div>

    <p
      v-if="refreshFailed"
      role="alert"
      class="px-3 py-2 mx-4 mb-0 text-sm rounded-lg shrink-0 bg-n-ruby-3 text-n-ruby-11"
      :class="{ 'sm:mx-6': wide }"
    >
      {{ t('WHATSAPP_TEMPLATES.PICKER.REFRESH_ERROR') }}
    </p>

    <p class="sr-only" role="status">
      {{
        isSearching && !isLoading
          ? t(
              'WHATSAPP_TEMPLATES.PICKER.FOUND',
              { n: found.length },
              found.length
            )
          : ''
      }}
    </p>

    <div
      ref="listRef"
      class="flex flex-col flex-1 min-h-0 gap-5 px-4 pt-0.5 pb-4 overflow-y-auto overscroll-contain"
      :class="{ 'sm:px-6 sm:pb-6': wide }"
      :aria-busy="isLoading"
      @keydown="onListKeydown"
    >
      <div
        v-if="isLoading"
        class="grid gap-3"
        :class="{ 'sm:grid-cols-2': wide }"
        data-test-id="templates-loading"
      >
        <span class="sr-only">
          {{ t('WHATSAPP_TEMPLATES.PICKER.LOADING') }}
        </span>
        <div
          v-for="n in 4"
          :key="n"
          class="h-40 rounded-xl bg-n-alpha-2 animate-pulse motion-reduce:animate-none"
        />
      </div>

      <div
        v-else-if="!found.length"
        class="flex flex-col items-center justify-center flex-1 gap-3 px-4 py-10 text-center"
        data-test-id="templates-empty"
      >
        <Icon
          :icon="
            isSearching && templates.length
              ? 'i-lucide-search-x'
              : 'i-lucide-message-square-dashed'
          "
          class="size-8 text-n-slate-9"
        />
        <template v-if="isSearching && templates.length">
          <p class="mb-0 text-sm text-n-slate-11 [overflow-wrap:anywhere]">
            {{ t('WHATSAPP_TEMPLATES.PICKER.NO_RESULTS', { query }) }}
          </p>
          <Button
            faded
            slate
            sm
            :label="t('WHATSAPP_TEMPLATES.PICKER.CLEAR_SEARCH')"
            @click="clearSearch"
          />
        </template>
        <p v-else class="max-w-sm mb-0 text-sm text-n-slate-11">
          {{ emptyText }}
        </p>
      </div>

      <template v-else>
        <section
          v-for="section in sections"
          :key="section.key"
          :aria-labelledby="`${id}-${section.key}`"
          :data-test-id="`templates-${section.key}`"
        >
          <h3
            :id="`${id}-${section.key}`"
            class="mb-2 text-xs font-medium text-n-slate-11"
          >
            {{ t(`WHATSAPP_TEMPLATES.PICKER.SECTIONS.${section.key}`) }}
          </h3>
          <ul
            class="grid gap-3 p-0 m-0 list-none reset-base"
            :class="{ 'sm:grid-cols-2': wide }"
          >
            <li
              v-for="item in section.items"
              :key="getTemplateKey(item.template)"
              class="min-w-0"
            >
              <TemplateCard
                :item="item"
                :templates="templates"
                @click="emit('select', item.template)"
              />
            </li>
          </ul>
        </section>
      </template>
    </div>
  </div>
</template>
