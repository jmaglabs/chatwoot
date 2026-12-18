<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import WhatsappFlowsAPI from 'dashboard/api/whatsappFlows';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import FlowPhonePreview from './builder/FlowPhonePreview.vue';
import { importFlowJson } from './builder/importer';
import { tokenInboxId } from './helpers';
import FlowErrorNotice from './FlowErrorNotice.vue';

// Read-only phone preview of the Flow screen, drawn from the pages saved in
// Chatwoot (the same drawing as the visual editor). It does not call Meta;
// only the "Fetch pages from Meta" button of a published Flow without a saved
// copy does, once.
const props = defineProps({
  flow: { type: Object, required: true },
});

const emit = defineEmits(['edit', 'saved']);

const { t } = useI18n();
const isLoading = ref(false);
const model = ref(null);
const unsupported = ref(false);
const loadError = ref('');
const errorInbox = ref(null);

const isDraft = computed(() => props.flow.status === 'DRAFT');
const isEmpty = computed(
  () =>
    !isLoading.value && !loadError.value && !model.value && !unsupported.value
);

// Meta's list of pages (from the last sync) differs from the saved copy: the
// Flow was changed elsewhere (Flow Builder) after it was saved here.
const isStale = computed(() => {
  if (!model.value || props.flow.pages_pending) return false;
  const metaIds = (props.flow.screens || []).map(screen => screen.id).sort();
  if (!metaIds.length) return false;
  const savedIds = model.value.screens.map(screen => screen.id).sort();
  return metaIds.join('|') !== savedIds.join('|');
});

const show = text => {
  model.value = null;
  unsupported.value = false;
  if (!text) return;
  const imported = importFlowJson(text);
  if (imported.model) model.value = imported.model;
  else unsupported.value = true;
};

const load = async ({ fromMeta = false } = {}) => {
  if (!fromMeta && !props.flow.has_local_pages) {
    show(null);
    return;
  }
  isLoading.value = true;
  loadError.value = '';
  errorInbox.value = null;
  try {
    const { data } = await WhatsappFlowsAPI.flowJson(
      props.flow.inbox_id,
      props.flow.id,
      { local: !fromMeta }
    );
    show(data?.flow_json);
    if (fromMeta && data?.flow_json) {
      emit('saved', { ...props.flow, has_local_pages: true });
    }
  } catch (error) {
    loadError.value =
      error?.response?.data?.error ||
      t('WHATSAPP_FLOWS.DETAIL.PREVIEW_LOAD_ERROR');
    errorInbox.value = tokenInboxId(error);
  } finally {
    isLoading.value = false;
  }
};

// A plain text key: a new flow object with the same marks does not read again.
watch(
  () => `${!!props.flow.has_local_pages}|${!!props.flow.pages_pending}`,
  () => load()
);

onMounted(() => load());
</script>

<template>
  <div
    class="flex flex-col gap-3 rounded-xl border border-n-weak p-4"
    data-test-id="flow-pages-preview"
  >
    <div class="flex flex-col gap-1">
      <h4 class="text-sm font-medium text-n-slate-12">
        {{ t('WHATSAPP_FLOWS.DETAIL.PREVIEW_TITLE') }}
      </h4>
      <p class="break-words text-xs text-n-slate-11">
        {{ t('WHATSAPP_FLOWS.DETAIL.PREVIEW_HINT') }}
      </p>
    </div>

    <p v-if="isLoading" class="text-sm text-n-slate-11">
      {{ t('WHATSAPP_FLOWS.DETAIL.PREVIEW_LOADING') }}
    </p>
    <FlowErrorNotice
      v-else-if="loadError"
      :message="loadError"
      :inbox-id="errorInbox"
      data-test-id="flow-preview-error"
    />
    <p
      v-else-if="unsupported"
      class="break-words text-sm text-n-slate-11"
      data-test-id="flow-preview-unsupported"
    >
      {{ t('WHATSAPP_FLOWS.DETAIL.PREVIEW_UNSUPPORTED') }}
    </p>
    <div
      v-else-if="isEmpty"
      class="flex flex-col items-center gap-3 rounded-lg bg-n-alpha-1 px-4 py-8 text-center"
      data-test-id="flow-preview-empty"
    >
      <Icon
        icon="i-lucide-smartphone"
        class="size-8 flex-shrink-0 text-n-slate-10"
      />
      <div class="flex flex-col gap-1">
        <p class="break-words text-sm font-medium text-n-slate-12">
          {{ t('WHATSAPP_FLOWS.DETAIL.PREVIEW_EMPTY') }}
        </p>
        <p class="break-words text-sm text-n-slate-11">
          {{
            isDraft
              ? t('WHATSAPP_FLOWS.DETAIL.PREVIEW_EMPTY_DRAFT')
              : t('WHATSAPP_FLOWS.DETAIL.PREVIEW_EMPTY_PUBLISHED')
          }}
        </p>
      </div>
      <NextButton
        v-if="isDraft"
        sm
        icon="i-lucide-pencil"
        :label="t('WHATSAPP_FLOWS.BUILDER.EDIT')"
        data-test-id="flow-preview-edit"
        @click="emit('edit')"
      />
      <NextButton
        v-else
        faded
        slate
        sm
        icon="i-lucide-download"
        :label="t('WHATSAPP_FLOWS.DETAIL.PREVIEW_FETCH')"
        data-test-id="flow-preview-fetch"
        @click="load({ fromMeta: true })"
      />
    </div>
    <template v-else-if="model">
      <p
        v-if="isStale"
        class="break-words text-sm text-n-amber-11"
        data-test-id="flow-preview-stale"
      >
        {{ t('WHATSAPP_FLOWS.DETAIL.PREVIEW_STALE') }}
      </p>
      <FlowPhonePreview
        :model="model"
        :active-key="model.screens[0]?.key || ''"
      />
    </template>
  </div>
</template>
