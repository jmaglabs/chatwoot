<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmLeadSourcesAPI from 'dashboard/api/crmLeadSources';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import { apiErrorMessage } from '../../composables/useFunnelBoard';
import {
  curlExample,
  htmlFormExample,
  leadSample,
  requiredFormNames,
  sourceFormFields,
} from '../../helpers/leadSources';

// Address of a source with ready-to-use examples, the test lead and the
// "new address" action. The examples follow the fields saved for the source.
const props = defineProps({
  source: { type: Object, required: true },
});

const emit = defineEmits(['updated', 'tested']);

const { t } = useI18n();

const regenerateDialog = ref(null);
const isRegenerating = ref(false);
const isTesting = ref(false);

const fields = computed(() => sourceFormFields(props.source));
const requireContact = computed(
  () => props.source.require_contact_identity !== false
);

const curl = computed(() =>
  curlExample(
    props.source.public_url,
    leadSample(fields.value, {
      name: t('CRM_LEAD_SOURCES.INTEGRATION.SAMPLE_NAME'),
      title: t('CRM_LEAD_SOURCES.INTEGRATION.SAMPLE_TITLE'),
      notes: t('CRM_LEAD_SOURCES.INTEGRATION.SAMPLE_MESSAGE'),
      text: t('CRM_LEAD_SOURCES.INTEGRATION.SAMPLE_TEXT'),
    })
  )
);

const htmlForm = computed(() =>
  htmlFormExample(
    props.source.public_url,
    fields.value,
    {
      name: t('CRM_LEAD_SOURCES.INTEGRATION.FORM_NAME'),
      email: t('CRM_LEAD_SOURCES.INTEGRATION.FORM_EMAIL'),
      phone: t('CRM_LEAD_SOURCES.INTEGRATION.FORM_PHONE'),
      title: t('CRM_LEAD_SOURCES.INTEGRATION.FORM_TITLE'),
      value: t('CRM_LEAD_SOURCES.INTEGRATION.FORM_VALUE'),
      notes: t('CRM_LEAD_SOURCES.INTEGRATION.FORM_MESSAGE'),
      submit: t('CRM_LEAD_SOURCES.INTEGRATION.FORM_SUBMIT'),
    },
    requireContact.value
  )
);

const fieldsHint = computed(() => {
  const names = requiredFormNames(
    fields.value,
    requireContact.value,
    t('CRM_LEAD_SOURCES.INTEGRATION.OR')
  );
  if (!names.length) return t('CRM_LEAD_SOURCES.INTEGRATION.FIELDS_HINT_ANY');
  return t('CRM_LEAD_SOURCES.INTEGRATION.FIELDS_HINT', {
    fields: names.join(', '),
  });
});

const copy = async text => {
  try {
    await copyTextToClipboard(text);
    useAlert(t('CRM_LEAD_SOURCES.INTEGRATION.COPIED'));
  } catch (error) {
    useAlert(t('CRM_LEAD_SOURCES.INTEGRATION.COPY_FAILED'));
  }
};

const sendTest = async () => {
  isTesting.value = true;
  try {
    const { data } = await CrmLeadSourcesAPI.sendTest(props.source.id);
    // Without a switched-on lead rule the test lead becomes a contact only.
    useAlert(
      data?.task
        ? t('CRM_LEAD_SOURCES.INTEGRATION.TEST_SENT')
        : t('CRM_LEAD_SOURCES.INTEGRATION.TEST_SENT_NO_CARD')
    );
    emit('tested');
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_LEAD_SOURCES.GENERIC_ERROR')));
  } finally {
    isTesting.value = false;
  }
};

const regenerate = async () => {
  isRegenerating.value = true;
  try {
    const { data } = await CrmLeadSourcesAPI.regenerateToken(props.source.id);
    regenerateDialog.value?.close();
    emit('updated', data);
    useAlert(t('CRM_LEAD_SOURCES.INTEGRATION.REGENERATED'));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_LEAD_SOURCES.GENERIC_ERROR')));
  } finally {
    isRegenerating.value = false;
  }
};
</script>

<template>
  <section
    class="flex flex-col gap-4 p-4 border rounded-xl border-n-weak"
    aria-labelledby="crm-lead-source-integration-title"
  >
    <div class="flex flex-col gap-1">
      <h2
        id="crm-lead-source-integration-title"
        class="text-base font-medium text-n-slate-12 mb-0"
      >
        {{ t('CRM_LEAD_SOURCES.INTEGRATION.TITLE') }}
      </h2>
      <p class="text-sm text-n-slate-11 mb-0">
        {{ t('CRM_LEAD_SOURCES.INTEGRATION.DESCRIPTION') }}
      </p>
    </div>

    <p
      v-if="!source.active"
      class="px-3 py-2 text-sm rounded-lg bg-n-amber-3 text-n-amber-11 mb-0"
    >
      {{ t('CRM_LEAD_SOURCES.INTEGRATION.INACTIVE') }}
    </p>

    <div class="flex flex-col gap-1">
      <label
        for="crm-lead-source-url"
        class="text-sm font-medium text-n-slate-12"
      >
        {{ t('CRM_LEAD_SOURCES.INTEGRATION.URL_LABEL') }}
      </label>
      <div class="flex items-center gap-2">
        <input
          id="crm-lead-source-url"
          :value="source.public_url"
          readonly
          class="flex-1 min-w-0 px-3 py-2 m-0 font-mono text-sm rounded-lg bg-n-alpha-1 text-n-slate-12 outline outline-1 -outline-offset-1 outline-n-weak"
          @focus="$event.target.select()"
        />
        <Button
          :label="t('CRM_LEAD_SOURCES.INTEGRATION.COPY')"
          icon="i-lucide-copy"
          size="sm"
          color="slate"
          variant="faded"
          type="button"
          data-action="copy-url"
          @click="copy(source.public_url)"
        />
      </div>
      <p class="text-sm text-n-slate-11 mb-0">
        {{ t('CRM_LEAD_SOURCES.INTEGRATION.URL_HINT') }}
      </p>
    </div>

    <div class="flex flex-col gap-1">
      <div class="flex items-center gap-2">
        <h3 class="flex-1 text-sm font-medium text-n-slate-12 mb-0">
          {{ t('CRM_LEAD_SOURCES.INTEGRATION.HTML_TITLE') }}
        </h3>
        <Button
          :label="t('CRM_LEAD_SOURCES.INTEGRATION.COPY')"
          icon="i-lucide-copy"
          size="xs"
          color="slate"
          variant="ghost"
          type="button"
          @click="copy(htmlForm)"
        />
      </div>
      <pre
        class="p-3 m-0 overflow-x-auto text-xs rounded-lg bg-n-alpha-1 text-n-slate-12"
      ><code>{{ htmlForm }}</code></pre>
    </div>

    <div class="flex flex-col gap-1">
      <div class="flex items-center gap-2">
        <h3 class="flex-1 text-sm font-medium text-n-slate-12 mb-0">
          {{ t('CRM_LEAD_SOURCES.INTEGRATION.CURL_TITLE') }}
        </h3>
        <Button
          :label="t('CRM_LEAD_SOURCES.INTEGRATION.COPY')"
          icon="i-lucide-copy"
          size="xs"
          color="slate"
          variant="ghost"
          type="button"
          @click="copy(curl)"
        />
      </div>
      <pre
        class="p-3 m-0 overflow-x-auto text-xs rounded-lg bg-n-alpha-1 text-n-slate-12"
      ><code>{{ curl }}</code></pre>
      <p class="text-sm text-n-slate-11 mb-0">
        {{ fieldsHint }}
      </p>
      <p class="text-sm text-n-slate-11 mb-0">
        {{ t('CRM_LEAD_SOURCES.INTEGRATION.ERRORS_HINT') }}
      </p>
    </div>

    <div class="flex flex-wrap items-center gap-2">
      <Button
        :label="t('CRM_LEAD_SOURCES.INTEGRATION.SEND_TEST')"
        icon="i-lucide-send"
        size="sm"
        type="button"
        :is-loading="isTesting"
        :disabled="isTesting"
        @click="sendTest"
      />
      <Button
        :label="t('CRM_LEAD_SOURCES.INTEGRATION.REGENERATE')"
        icon="i-lucide-refresh-cw"
        size="sm"
        color="slate"
        variant="faded"
        type="button"
        @click="regenerateDialog?.open()"
      />
    </div>

    <Dialog
      ref="regenerateDialog"
      type="edit"
      :title="t('CRM_LEAD_SOURCES.INTEGRATION.REGENERATE_TITLE')"
      :description="t('CRM_LEAD_SOURCES.INTEGRATION.REGENERATE_DESCRIPTION')"
      :confirm-button-label="t('CRM_LEAD_SOURCES.INTEGRATION.REGENERATE')"
      :cancel-button-label="t('CRM_LEAD_SOURCES.CANCEL')"
      :is-loading="isRegenerating"
      @confirm="regenerate"
    />
  </section>
</template>
