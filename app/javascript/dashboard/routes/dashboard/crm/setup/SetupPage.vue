<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmSetupAPI from 'dashboard/api/crmSetup';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import CrmPageLayout from '../components/CrmPageLayout.vue';
import { ROUTES } from '../aiAgents/helpers';
import { SETUP_STEPS } from './helpers';
import SetupChannels from './SetupChannels.vue';
import SetupAi from './SetupAi.vue';
import SetupAgent from './SetupAgent.vue';
import SetupDone from './SetupDone.vue';

// Configuração inicial: channels, AI key and limit, first agent, checklist.
// Every step can be skipped; "Sair da configuração" stops it from opening by
// itself, and the AI agents page opens it again.
const { t } = useI18n();
const router = useRouter();
const { accountId } = useAccount();

const STEP_LABELS = {
  channels: () => t('CRM_SETUP.STEPS.CHANNELS'),
  ai: () => t('CRM_SETUP.STEPS.AI'),
  agent: () => t('CRM_SETUP.STEPS.AGENT'),
  done: () => t('CRM_SETUP.STEPS.DONE'),
};

const stepIndex = ref(0);
const summary = ref({});
const isLoading = ref(true);
const loadFailed = ref(false);
const isRefreshing = ref(false);
const isFinishing = ref(false);

const step = computed(() => SETUP_STEPS[stepIndex.value]);
const isLast = computed(() => stepIndex.value === SETUP_STEPS.length - 1);
const hasKey = computed(() => (summary.value.ai_providers || []).length > 0);

const load = async ({ quiet = false } = {}) => {
  if (quiet) isRefreshing.value = true;
  else isLoading.value = true;
  loadFailed.value = false;
  try {
    const { data } = await CrmSetupAPI.get();
    summary.value = data || {};
  } catch (_) {
    if (!quiet) loadFailed.value = true;
  } finally {
    isLoading.value = false;
    isRefreshing.value = false;
  }
};

const refresh = () => load({ quiet: true });

const goTo = index => {
  stepIndex.value = Math.min(Math.max(index, 0), SETUP_STEPS.length - 1);
  refresh();
};

const finish = async (ending, target) => {
  if (isFinishing.value) return;
  isFinishing.value = true;
  try {
    await CrmSetupAPI.finish(ending);
    router.push({ name: target, params: { accountId: accountId.value } });
  } catch (_) {
    useAlert(t('CRM_SETUP.SAVE_ERROR'));
  } finally {
    isFinishing.value = false;
  }
};

const exitSetup = () => finish('skipped', 'home');
const completeSetup = () => finish('done', ROUTES.INDEX);

onMounted(load);
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_SETUP.TITLE')"
    :description="t('CRM_SETUP.DESCRIPTION')"
  >
    <template #actions>
      <Button
        data-testid="setup-exit"
        :label="t('CRM_SETUP.EXIT')"
        :title="t('CRM_SETUP.EXIT_HELP')"
        slate
        ghost
        sm
        type="button"
        :is-loading="isFinishing"
        @click="exitSetup"
      />
    </template>

    <div
      v-if="isLoading"
      class="flex items-center gap-2 text-n-slate-11 text-body-main"
      data-testid="setup-loading"
    >
      <Spinner />
      {{ t('CRM_SETUP.LOADING') }}
    </div>

    <div
      v-else-if="loadFailed"
      role="alert"
      class="flex flex-wrap items-center justify-between gap-3 px-4 py-3 rounded-xl bg-n-ruby-3 text-n-ruby-11 text-body-main"
    >
      <span class="min-w-0 break-words">{{ t('CRM_SETUP.LOAD_ERROR') }}</span>
      <Button
        data-testid="setup-retry"
        :label="t('CRM_SETUP.RETRY')"
        slate
        faded
        sm
        type="button"
        @click="load()"
      />
    </div>

    <template v-else>
      <nav class="flex flex-col gap-2" data-testid="setup-steps">
        <p class="mb-0 text-label-small text-n-slate-11">
          {{
            t('CRM_SETUP.STEP_OF', {
              current: stepIndex + 1,
              total: SETUP_STEPS.length,
            })
          }}
        </p>
        <ol class="flex flex-wrap gap-2 m-0 list-none">
          <li v-for="(name, index) in SETUP_STEPS" :key="name">
            <button
              type="button"
              :data-testid="`setup-step-${name}`"
              :aria-current="index === stepIndex ? 'step' : undefined"
              class="px-3 py-1 rounded-lg text-label-small break-words"
              :class="
                index === stepIndex
                  ? 'bg-n-brand text-white'
                  : 'bg-n-alpha-2 text-n-slate-11 hover:text-n-slate-12'
              "
              @click="goTo(index)"
            >
              {{
                t('CRM_SETUP.STEP_LABEL', {
                  number: index + 1,
                  name: STEP_LABELS[name](),
                })
              }}
            </button>
          </li>
        </ol>
      </nav>

      <SetupChannels
        v-if="step === 'channels'"
        :inboxes="summary.inboxes || []"
        :is-refreshing="isRefreshing"
        @refresh="refresh"
      />
      <SetupAi v-else-if="step === 'ai'" @changed="refresh" />
      <SetupAgent
        v-else-if="step === 'agent'"
        :has-key="hasKey"
        :agents-count="summary.ai_agents_count || 0"
        :assistant-providers="summary.assistant_providers || []"
        @changed="refresh"
      />
      <SetupDone v-else :summary="summary" />

      <div
        class="flex flex-wrap items-center justify-between gap-3 pt-4 border-t border-n-weak"
      >
        <Button
          v-if="stepIndex > 0"
          data-testid="setup-back"
          :label="t('CRM_SETUP.BACK')"
          icon="i-lucide-chevron-left"
          slate
          faded
          sm
          type="button"
          @click="goTo(stepIndex - 1)"
        />
        <span v-else />
        <div class="flex flex-wrap items-center gap-2">
          <template v-if="!isLast">
            <Button
              data-testid="setup-skip"
              :label="t('CRM_SETUP.SKIP_STEP')"
              slate
              ghost
              sm
              type="button"
              @click="goTo(stepIndex + 1)"
            />
            <Button
              data-testid="setup-next"
              :label="t('CRM_SETUP.NEXT')"
              sm
              type="button"
              @click="goTo(stepIndex + 1)"
            />
          </template>
          <Button
            v-else
            data-testid="setup-finish"
            :label="t('CRM_SETUP.FINISH')"
            sm
            type="button"
            :is-loading="isFinishing"
            @click="completeSetup"
          />
        </div>
      </div>
    </template>
  </CrmPageLayout>
</template>
