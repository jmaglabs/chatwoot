<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useMapGetter } from 'dashboard/composables/store';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import Button from 'dashboard/components-next/button/Button.vue';
import { LIMITS } from '../helpers';

// Which new conversations the agent takes: what the customer wrote, the labels
// of the conversation or contact, and the funnels where the contact has an open
// card. A conversation it already answers, or that another agent or a router
// passed to it, is not filtered.
defineProps({
  fieldClass: { type: String, required: true },
});
const form = defineModel({ type: Object, required: true });

const { t } = useI18n();
const store = useStore();
const labels = useMapGetter('labels/getConversationLabels');
const funnels = ref([]);
const keyword = ref('');

const listOf = list => form.value.filters[list] || [];
const setList = (list, items) => {
  form.value.filters = { ...form.value.filters, [list]: items };
};
const isFull = list => listOf(list).length >= LIMITS.FILTER_ITEMS;
const add = (list, item) => {
  if (item === '' || item === null || listOf(list).includes(item)) return;
  if (isFull(list)) return;
  setList(list, [...listOf(list), item]);
};
const remove = (list, item) => {
  setList(
    list,
    listOf(list).filter(value => value !== item)
  );
};

const addKeyword = () => {
  const text = keyword.value.trim().slice(0, LIMITS.KEYWORD);
  if (!text) return;
  add('keywords', text.toLowerCase());
  keyword.value = '';
};

const funnelName = id =>
  funnels.value.find(funnel => funnel.id === id)?.name || `#${id}`;

const CHOICES = computed(() => [
  {
    list: 'include_labels',
    options: (labels.value || []).map(label => ({
      value: label.title,
      name: label.title,
    })),
    empty: t('CRM_AI_AGENTS.FILTERS.NO_LABELS'),
    name: title => title,
  },
  {
    list: 'exclude_labels',
    options: (labels.value || []).map(label => ({
      value: label.title,
      name: label.title,
    })),
    empty: t('CRM_AI_AGENTS.FILTERS.NO_LABELS'),
    name: title => title,
  },
  {
    list: 'include_funnel_ids',
    options: funnels.value.map(funnel => ({
      value: funnel.id,
      name: funnel.name,
    })),
    empty: t('CRM_AI_AGENTS.FILTERS.NO_FUNNELS'),
    name: funnelName,
  },
  {
    list: 'exclude_funnel_ids',
    options: funnels.value.map(funnel => ({
      value: funnel.id,
      name: funnel.name,
    })),
    empty: t('CRM_AI_AGENTS.FILTERS.NO_FUNNELS'),
    name: funnelName,
  },
]);
const optionsLeft = choice =>
  choice.options.filter(option => !listOf(choice.list).includes(option.value));
const choose = (choice, event) => {
  const option = choice.options[Number(event.target.value)];
  if (option) add(choice.list, option.value);
  event.target.value = '';
};
const indexOf = (choice, option) => choice.options.indexOf(option);

const loadFunnels = async () => {
  try {
    const { data } = await CrmFunnelsAPI.get();
    funnels.value = data.payload || [];
  } catch (error) {
    funnels.value = [];
  }
};

onMounted(() => {
  store.dispatch('labels/get');
  loadFunnels();
});
</script>

<template>
  <section class="flex flex-col gap-4" data-testid="ai-agent-filters">
    <div class="flex flex-col gap-1">
      <h2 class="mb-0 text-sm font-medium text-n-slate-12">
        {{ t('CRM_AI_AGENTS.FILTERS.TITLE') }}
      </h2>
      <p class="mb-0 text-xs text-n-slate-11">
        {{ t('CRM_AI_AGENTS.FILTERS.HELP') }}
      </p>
    </div>

    <div class="flex flex-col gap-2">
      <label
        for="ai-agent-keyword"
        class="flex flex-col gap-1 text-sm text-n-slate-12"
      >
        {{ t('CRM_AI_AGENTS.FILTERS.KEYWORDS') }}
        <span class="text-xs text-n-slate-11">
          {{ t('CRM_AI_AGENTS.FILTERS.KEYWORDS_HELP') }}
        </span>
      </label>
      <div class="flex items-center gap-2">
        <input
          id="ai-agent-keyword"
          v-model="keyword"
          data-testid="ai-agent-keyword"
          type="text"
          class="min-w-0 !mb-0"
          :maxlength="LIMITS.KEYWORD"
          :disabled="isFull('keywords')"
          :placeholder="t('CRM_AI_AGENTS.FILTERS.KEYWORD_PLACEHOLDER')"
          :class="fieldClass"
          @keydown.enter.prevent="addKeyword"
        />
        <Button
          type="button"
          data-testid="ai-agent-keyword-add"
          class="shrink-0"
          :label="t('CRM_AI_AGENTS.FILTERS.ADD')"
          variant="faded"
          color="slate"
          size="sm"
          :disabled="!keyword.trim() || isFull('keywords')"
          @click="addKeyword"
        />
      </div>
      <ul
        v-if="listOf('keywords').length"
        class="flex flex-wrap gap-2 m-0 list-none"
      >
        <li
          v-for="item in listOf('keywords')"
          :key="item"
          data-testid="ai-agent-filter-item"
          class="flex items-center max-w-full min-w-0 gap-1 py-1 text-sm rounded-lg ltr:pl-2 rtl:pr-2 bg-n-alpha-2 text-n-slate-12"
        >
          <span class="min-w-0 break-words">{{ item }}</span>
          <button
            type="button"
            class="flex items-center justify-center p-0 bg-transparent border-0 shrink-0 size-6 text-n-slate-11 hover:text-n-slate-12"
            :aria-label="t('CRM_AI_AGENTS.FILTERS.REMOVE', { name: item })"
            @click="remove('keywords', item)"
          >
            <span class="i-lucide-x size-3.5" aria-hidden="true" />
          </button>
        </li>
      </ul>
    </div>

    <div
      v-for="choice in CHOICES"
      :key="choice.list"
      class="flex flex-col gap-2"
      :data-testid="`ai-agent-filter-${choice.list}`"
    >
      <label
        :for="`ai-agent-filter-${choice.list}-select`"
        class="text-sm text-n-slate-12"
      >
        {{ t(`CRM_AI_AGENTS.FILTERS.${choice.list.toUpperCase()}`) }}
      </label>
      <p v-if="!choice.options.length" class="mb-0 text-xs text-n-slate-11">
        {{ choice.empty }}
      </p>
      <select
        v-else
        :id="`ai-agent-filter-${choice.list}-select`"
        data-testid="ai-agent-filter-select"
        class="!mb-0 ltr:pr-6 rtl:pl-6"
        :class="fieldClass"
        :disabled="!optionsLeft(choice).length || isFull(choice.list)"
        @change="event => choose(choice, event)"
      >
        <option value="">{{ t('CRM_AI_AGENTS.FILTERS.CHOOSE') }}</option>
        <option
          v-for="option in optionsLeft(choice)"
          :key="option.value"
          :value="indexOf(choice, option)"
        >
          {{ option.name }}
        </option>
      </select>
      <ul
        v-if="listOf(choice.list).length"
        class="flex flex-wrap gap-2 m-0 list-none"
      >
        <li
          v-for="item in listOf(choice.list)"
          :key="item"
          data-testid="ai-agent-filter-item"
          class="flex items-center max-w-full min-w-0 gap-1 py-1 text-sm rounded-lg ltr:pl-2 rtl:pr-2 bg-n-alpha-2 text-n-slate-12"
        >
          <span class="min-w-0 break-words">{{ choice.name(item) }}</span>
          <button
            type="button"
            class="flex items-center justify-center p-0 bg-transparent border-0 shrink-0 size-6 text-n-slate-11 hover:text-n-slate-12"
            :aria-label="
              t('CRM_AI_AGENTS.FILTERS.REMOVE', { name: choice.name(item) })
            "
            @click="remove(choice.list, item)"
          >
            <span class="i-lucide-x size-3.5" aria-hidden="true" />
          </button>
        </li>
      </ul>
    </div>
  </section>
</template>
