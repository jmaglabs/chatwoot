<script setup>
import { computed, nextTick, onMounted, reactive, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { AiTeamAgentsAPI } from 'dashboard/api/crmAiTeam';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import AiAuditCriteria from '../../aiAgents/components/AiAuditCriteria.vue';
import AiAuditSettings from '../../aiAgents/components/AiAuditSettings.vue';
import AiTeamInstructions from './AiTeamInstructions.vue';
import { AUDITOR_SETUP_QUERY, apiError, curatorSetupRoute } from '../helpers';

// The AI of Avaliações (the Auditor), on top of its page: its switch saves at
// once; "Configurar avaliação" opens its dialog with the criteria, when and
// what it rates and its instructions. ?configurar=auditor opens it from a
// link. It rates in the same reading the Brain learns from, so when and how
// many conversations are read is set there. Administrators only.
// Nothing changes until Salvar; the criteria are a list with their own buttons,
// so they save on their own.
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const agents = ref([]);
const hasError = ref(false);
const isSaving = ref(false);

const auditor = computed(() =>
  agents.value.find(
    agent => agent.kind === 'auditor' && agent.available && agent.allowed
  )
);
// The cost of a day of the shared reading is shown in the Brain.
const costInBrain = computed(() => {
  const learning = agents.value.find(
    agent => agent.kind === 'curator'
  )?.learning;
  return Boolean(learning?.daily) && learning.schedule === 'daily';
});
const brainRoute = computed(() => {
  const { name, query } = curatorSetupRoute();
  return accountScopedRoute(name, {}, query);
});

const load = async () => {
  hasError.value = false;
  try {
    const { data } = await AiTeamAgentsAPI.get();
    agents.value = data.payload || [];
  } catch (error) {
    hasError.value = true;
  }
};

const update = async changes => {
  const { data } = await AiTeamAgentsAPI.update('auditor', changes);
  agents.value = agents.value.map(item =>
    item.kind === data.kind ? data : item
  );
};

const toggle = async () => {
  isSaving.value = true;
  try {
    await update({ enabled: !auditor.value.enabled });
    useAlert(t('CRM_AI_TEAM.SETTINGS.SAVED'));
  } catch (error) {
    useAlert(apiError(error, t('CRM_AI_TEAM.GENERIC_ERROR')));
  } finally {
    isSaving.value = false;
  }
};

const form = reactive({ enabled: false, custom_instructions: '' });
const setup = ref(null);
const setupError = ref(false);
const loadSetup = async () => {
  setupError.value = false;
  try {
    const { data } = await CrmAiAuditAPI.show();
    setup.value = data;
  } catch (error) {
    // What is already on the screen stays, with what was typed in it.
    if (setup.value) useAlert(t('CRM_AI_AUDIT.LOAD_ERROR'));
    else setupError.value = true;
  }
};

const text = computed(() => String(form.custom_instructions || '').trim());
const max = computed(() => auditor.value?.max_instructions || 2000);
const textTooLong = computed(
  () =>
    Boolean(auditor.value?.instructions) &&
    Array.from(text.value).length > max.value
);
// Only what changed goes to the API.
const changes = computed(() => {
  const saved = auditor.value;
  if (!saved) return {};
  return {
    ...(form.enabled !== Boolean(saved.enabled)
      ? { enabled: form.enabled }
      : {}),
    ...(saved.instructions && text.value !== (saved.custom_instructions || '')
      ? { custom_instructions: text.value }
      : {}),
  };
});

const criteriaList = ref(null);
const auditSettings = ref(null);
const auditChanged = computed(() => Boolean(auditSettings.value?.isDirty));
const auditInvalid = computed(
  () => auditChanged.value && !auditSettings.value.isValid
);
const isWriting = computed(() => Boolean(criteriaList.value?.isWriting));
const needsCriteria = computed(
  () =>
    form.enabled &&
    Boolean(setup.value) &&
    !(setup.value.criteria || []).some(criterion => criterion.active)
);
// It stops the saving only when the switch or what is rated changes.
const criteriaMissing = computed(
  () =>
    needsCriteria.value && ('enabled' in changes.value || auditChanged.value)
);
const canSave = computed(
  () =>
    (Object.keys(changes.value).length > 0 || auditChanged.value) &&
    !textTooLong.value &&
    !auditInvalid.value &&
    !criteriaMissing.value &&
    !isSaving.value
);

const dialog = ref(null);
const isOpen = ref(false);
// Opens with the saved values: what was typed and not saved is gone.
const openDialog = async () => {
  await nextTick();
  Object.assign(form, {
    enabled: Boolean(auditor.value.enabled),
    custom_instructions: auditor.value.custom_instructions || '',
  });
  setup.value = null;
  isOpen.value = true;
  dialog.value?.open();
  loadSetup();
};
const configuring = computed(
  () => route.query?.configurar === AUDITOR_SETUP_QUERY
);
// It opens through the address, so it can be shared and Back closes it.
const open = () => {
  if (!configuring.value) {
    router.push({
      query: { ...route.query, configurar: AUDITOR_SETUP_QUERY },
    });
  }
};
watch(
  () => configuring.value && Boolean(auditor.value),
  asked => {
    if (asked) openDialog();
    else if (isOpen.value) dialog.value?.close();
  },
  { immediate: true }
);
const onClosed = () => {
  isOpen.value = false;
  if (configuring.value) {
    router.replace({ query: { ...route.query, configurar: undefined } });
  }
};

// The Critérios e horário have their own buttons, so they must not send the
// form of the dialog: Enter in one of their fields does nothing (a criterion
// being written is its own form and still takes Enter), and the submit of that
// form stops here.
const keepEnterInSetup = event => {
  const field = event.target;
  if (field?.tagName !== 'INPUT') return;
  if (field.form && field.form.contains(event.currentTarget)) {
    event.preventDefault();
  }
};

const save = async () => {
  if (!canSave.value) return;
  isSaving.value = true;
  try {
    if (Object.keys(changes.value).length) await update(changes.value);
    if (auditChanged.value) {
      const { data } = await CrmAiAuditAPI.update(auditSettings.value.params());
      setup.value = data;
    }
    useAlert(t('CRM_AI_TEAM.SETTINGS.SAVED'));
    // A criterion being written is not saved here: the dialog waits for it.
    if (!isWriting.value) dialog.value?.close();
  } catch (error) {
    useAlert(apiError(error, t('CRM_AI_TEAM.GENERIC_ERROR')));
  } finally {
    isSaving.value = false;
  }
};

onMounted(load);
</script>

<template>
  <div
    v-if="hasError"
    class="flex flex-wrap items-center gap-3"
    data-testid="evaluate-setup-error"
  >
    <p class="m-0 text-sm break-words text-n-ruby-11">
      {{ t('CRM_AI_TEAM.LOAD_ERROR') }}
    </p>
    <Button
      type="button"
      size="sm"
      variant="faded"
      color="slate"
      :label="t('CRM_AI_TEAM.RETRY')"
      data-testid="evaluate-setup-retry"
      @click="load"
    />
  </div>
  <section
    v-else-if="auditor"
    class="flex flex-col min-w-0 gap-3 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak bg-n-solid-1"
    data-testid="evaluate-setup"
  >
    <div class="flex items-start justify-between min-w-0 gap-3">
      <div class="flex flex-col min-w-0 gap-1">
        <h2 class="flex gap-2 m-0 text-sm font-medium text-n-slate-12">
          <span
            class="mt-0.5 i-lucide-bot size-4 shrink-0 text-n-iris-11"
            aria-hidden="true"
          />
          <span class="min-w-0 break-words">
            {{ t('CRM_AI_TEAM.EVALUATE_SETUP.TITLE') }}
          </span>
        </h2>
        <p class="m-0 text-sm break-words text-n-slate-11">
          {{
            auditor.enabled
              ? t('CRM_AI_TEAM.EVALUATE_SETUP.ON')
              : t('CRM_AI_TEAM.EVALUATE_SETUP.OFF')
          }}
        </p>
      </div>
      <Switch
        :model-value="auditor.enabled"
        :disabled="isSaving"
        :aria-label="t('CRM_AI_TEAM.CURATOR.EVALUATE_SWITCH')"
        class="mt-0.5 shrink-0"
        data-testid="evaluate-setup-switch"
        @update:model-value="toggle"
      />
    </div>
    <Button
      type="button"
      size="sm"
      variant="faded"
      color="slate"
      class="self-start max-w-full"
      icon="i-lucide-sliders-horizontal"
      :label="t('CRM_AI_TEAM.EVALUATE_SETUP.CONFIGURE')"
      data-testid="evaluate-setup-open"
      @click="open"
    />
  </section>
  <Dialog
    ref="dialog"
    width="3xl"
    overflow-y-auto
    :title="t('CRM_AI_TEAM.EVALUATE_SETUP.DIALOG_TITLE')"
    :description="t('CRM_AI_TEAM.AGENTS.AUDITOR.DESCRIPTION')"
    :confirm-button-label="t('CRM_AI_TEAM.SETTINGS.SAVE')"
    :cancel-button-label="t('CRM_AI_TEAM.SETTINGS.CANCEL')"
    :disable-confirm-button="!canSave"
    :is-loading="isSaving"
    @confirm="save"
    @close="onClosed"
  >
    <section
      v-if="isOpen && auditor"
      class="flex flex-col min-w-0 gap-4"
      data-testid="ai-team-auditor-setup"
      @keydown.enter="keepEnterInSetup"
      @submit.stop
    >
      <div class="flex items-start min-w-0 gap-3">
        <Switch
          v-model="form.enabled"
          class="mt-0.5 shrink-0"
          :aria-label="t('CRM_AI_TEAM.CURATOR.EVALUATE_SWITCH')"
          data-testid="evaluate-setup-dialog-switch"
        />
        <span class="flex flex-col min-w-0 gap-0.5">
          <span class="text-sm font-medium break-words text-n-slate-12">
            {{ t('CRM_AI_TEAM.CURATOR.EVALUATE') }}
          </span>
          <span class="text-xs break-words text-n-slate-11">
            {{ t('CRM_AI_TEAM.CURATOR.EVALUATE_HELP') }}
          </span>
        </span>
      </div>
      <p
        v-if="!form.enabled"
        class="m-0 p-3 text-sm break-words rounded-lg bg-n-amber-2 text-n-amber-11"
        data-testid="ai-team-evaluate-off"
      >
        {{ t('CRM_AI_TEAM.CURATOR.EVALUATE_OFF') }}
      </p>
      <p
        v-if="needsCriteria"
        role="alert"
        class="m-0 text-sm break-words text-n-ruby-11"
        data-testid="ai-team-evaluate-needs-criteria"
      >
        {{ t('CRM_AI_TEAM.CURATOR.NEEDS_CRITERIA') }}
      </p>
      <p class="m-0 text-xs break-words text-n-slate-11">
        {{
          costInBrain
            ? t('CRM_AI_TEAM.EVALUATE_SETUP.READING_AND_COST')
            : t('CRM_AI_TEAM.EVALUATE_SETUP.READING')
        }}
        <router-link
          :to="brainRoute"
          class="text-n-blue-11 hover:underline"
          data-testid="evaluate-setup-brain-link"
        >
          {{ t('CRM_AI_TEAM.EVALUATE_SETUP.BRAIN_LINK') }}
        </router-link>
      </p>
      <div v-if="setupError" class="flex flex-col items-start gap-2">
        <p role="alert" class="m-0 text-sm break-words text-n-ruby-11">
          {{ t('CRM_AI_AUDIT.LOAD_ERROR') }}
        </p>
        <Button
          :label="t('CRM_AI_AUDIT.RETRY')"
          variant="faded"
          size="sm"
          type="button"
          @click="loadSetup"
        />
      </div>
      <div v-else-if="!setup" class="flex justify-center py-6">
        <Spinner />
      </div>
      <template v-else>
        <AiAuditCriteria
          ref="criteriaList"
          :criteria="setup.criteria"
          @changed="loadSetup"
        />
        <p
          v-if="isWriting"
          role="status"
          class="m-0 text-xs break-words text-n-amber-11"
          data-testid="evaluate-setup-writing"
        >
          {{ t('CRM_AI_TEAM.EVALUATE_SETUP.WRITING') }}
        </p>
        <AiAuditSettings
          ref="auditSettings"
          :data="setup"
          embedded
          :show-estimate="!costInBrain"
        />
      </template>
      <AiTeamInstructions
        v-if="auditor.instructions"
        v-model="form.custom_instructions"
        kind="auditor"
        :max="max"
        :label="t('CRM_AI_TEAM.CURATOR.EVALUATE_INSTRUCTIONS')"
      />
    </section>
  </Dialog>
</template>
