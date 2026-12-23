<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { localeTag } from '../../../settings/crmAi/helpers';
import { loadOpenrouterModels, searchModels } from '../openrouterModels';

// The model of an AI agent (or of the AI without an agent) among the chat models
// of OpenRouter: a search and a list with the price of each one, in US dollars
// per 1 million tokens, input and output. The list is public (no key, no cost)
// and loads once per page. When it does not load, the model id is typed.
defineProps({
  testPrefix: { type: String, default: 'ai-agent' },
  fieldClass: { type: String, default: '' },
});
const model = defineModel({ type: String, default: '' });
const { t, locale } = useI18n();

// Shown at once; the search finds the rest.
const MAX_SHOWN = 50;

const isLoading = ref(true);
const loadFailed = ref(false);
const models = ref([]);
const search = ref('');

onMounted(async () => {
  try {
    models.value = await loadOpenrouterModels();
    loadFailed.value = models.value.length === 0;
  } catch (_) {
    loadFailed.value = true;
  } finally {
    isLoading.value = false;
  }
});

const matches = computed(() => searchModels(models.value, search.value));
const shown = computed(() => matches.value.slice(0, MAX_SHOWN));
const selected = computed(
  () => models.value.find(item => item.id === model.value) || null
);

const formatPrice = value => {
  const price = Number(value);
  if (!price) return t('CRM_AI.CHOICE.OPENROUTER.FREE');
  return new Intl.NumberFormat(localeTag(locale.value), {
    style: 'currency',
    currency: 'USD',
    minimumFractionDigits: 2,
    maximumFractionDigits: price < 1 ? 4 : 2,
  }).format(price);
};
const priceText = item =>
  t('CRM_AI.CHOICE.OPENROUTER.PRICE', {
    input: formatPrice(item.input_price),
    output: formatPrice(item.output_price),
  });

const choose = item => {
  model.value = item.id;
};
</script>

<template>
  <div
    class="flex flex-col min-w-0 gap-2 sm:col-span-2"
    :data-testid="`${testPrefix}-openrouter-models`"
  >
    <span class="text-sm text-n-slate-12">{{ t('CRM_AI.CHOICE.MODEL') }}</span>
    <div
      v-if="model"
      class="flex flex-col min-w-0 gap-0.5 rounded-lg bg-n-alpha-1 px-3 py-2"
      :data-testid="`${testPrefix}-openrouter-selected`"
    >
      <span class="text-sm font-medium text-n-slate-12 break-words">
        {{ selected ? selected.name : model }}
      </span>
      <span class="text-xs text-n-slate-11 break-all">{{ model }}</span>
      <span v-if="selected" class="text-xs text-n-slate-11 break-words">
        {{ priceText(selected) }}
      </span>
    </div>

    <div
      v-if="isLoading"
      class="flex items-center gap-2 text-sm text-n-slate-11"
      :data-testid="`${testPrefix}-openrouter-loading`"
    >
      <Spinner />
      {{ t('CRM_AI.CHOICE.OPENROUTER.LOADING') }}
    </div>

    <template v-else-if="loadFailed">
      <p
        role="status"
        class="mb-0 text-xs text-n-amber-11 break-words"
        :data-testid="`${testPrefix}-openrouter-error`"
      >
        {{ t('CRM_AI.CHOICE.OPENROUTER.LOAD_ERROR') }}
      </p>
      <input
        v-model="model"
        :data-testid="`${testPrefix}-model`"
        type="text"
        maxlength="120"
        autocomplete="off"
        spellcheck="false"
        :aria-label="t('CRM_AI.CHOICE.MODEL')"
        :placeholder="t('CRM_AI.CHOICE.OPENROUTER.ID_PLACEHOLDER')"
        :class="fieldClass"
      />
    </template>

    <template v-else>
      <input
        v-model="search"
        type="search"
        autocomplete="off"
        spellcheck="false"
        :data-testid="`${testPrefix}-openrouter-search`"
        :aria-label="t('CRM_AI.CHOICE.OPENROUTER.SEARCH')"
        :placeholder="t('CRM_AI.CHOICE.OPENROUTER.SEARCH_PLACEHOLDER')"
        :class="fieldClass"
      />
      <ul
        role="listbox"
        :aria-label="t('CRM_AI.CHOICE.MODEL')"
        class="flex flex-col m-0 list-none overflow-y-auto max-h-72 rounded-lg outline outline-1 -outline-offset-1 outline-n-weak divide-y divide-n-weak"
        :data-testid="`${testPrefix}-openrouter-list`"
      >
        <li
          v-for="item in shown"
          :key="item.id"
          role="option"
          :aria-selected="item.id === model"
          class="min-w-0"
        >
          <button
            type="button"
            class="flex flex-col w-full min-w-0 gap-0.5 px-3 py-2 text-start hover:bg-n-alpha-1 focus:outline-none focus-visible:bg-n-alpha-2"
            :class="{ 'bg-n-alpha-2': item.id === model }"
            :data-testid="`${testPrefix}-openrouter-option`"
            :data-model="item.id"
            @click="choose(item)"
          >
            <span class="text-sm text-n-slate-12 break-words">
              {{ item.name }}
            </span>
            <span class="text-xs text-n-slate-11 break-all">{{ item.id }}</span>
            <span class="text-xs text-n-slate-11 break-words">
              {{ priceText(item) }}
              <template v-if="item.images">
                · {{ t('CRM_AI.CHOICE.OPENROUTER.IMAGES') }}
              </template>
              <template v-if="!item.tools">
                · {{ t('CRM_AI.CHOICE.OPENROUTER.NO_TOOLS') }}
              </template>
            </span>
          </button>
        </li>
        <li
          v-if="!shown.length"
          class="px-3 py-2 text-sm text-n-slate-11 break-words"
          :data-testid="`${testPrefix}-openrouter-empty`"
        >
          {{ t('CRM_AI.CHOICE.OPENROUTER.NO_MATCH') }}
        </li>
      </ul>
      <p
        v-if="matches.length > shown.length"
        class="mb-0 text-xs text-n-slate-11 break-words"
      >
        {{
          t('CRM_AI.CHOICE.OPENROUTER.MORE', {
            shown: shown.length,
            total: matches.length,
          })
        }}
      </p>
    </template>
  </div>
</template>
