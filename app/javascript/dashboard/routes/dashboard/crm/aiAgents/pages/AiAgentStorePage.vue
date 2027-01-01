<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import CrmAiAgentStoreAPI from 'dashboard/api/crmAiAgentStore';
import Button from 'dashboard/components-next/button/Button.vue';
import ScreenTabs from 'dashboard/components-next/screenTabs/ScreenTabs.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import AiSetupWarning from '../components/AiSetupWarning.vue';
import AgentInterview from '../components/AgentInterview.vue';
import AgentWork from '../components/AgentWork.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import { ROUTES } from '../helpers';
import { STORE_AREAS } from '../storeHelpers';

// The agent store: ready agents of marketing and sales hired in one click, the
// interview that creates another one, and "Pedir trabalho" to any of them.
// Every agent is born turned off and is turned on in its own page.
const { t } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const templates = ref([]);
const providers = ref([]);
const agents = ref([]);
const isLoading = ref(true);
const hasError = ref(false);
const hiringKey = ref('');
// The agent asked for work, or true while the interview is open.
const working = ref(null);
const isCreating = ref(false);

const areaTitle = area =>
  area === 'sales'
    ? t('CRM_AI_STORE.AREAS.SALES')
    : t('CRM_AI_STORE.AREAS.MARKETING');

const areas = computed(() =>
  STORE_AREAS.map(area => ({
    id: area,
    items: templates.value.filter(item => item.area === area),
  })).filter(area => area.items.length)
);
const hiredCount = computed(
  () => templates.value.filter(item => item.agent).length
);
const others = computed(() => {
  const hired = templates.value.map(item => item.agent?.id);
  return agents.value.filter(agent => !hired.includes(agent.id));
});

const apply = data => {
  templates.value = data.templates;
  providers.value = data.assistant_providers;
};

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const [store, list] = await Promise.all([
      CrmAiAgentStoreAPI.get(),
      CrmAiAgentsAPI.get(),
    ]);
    apply(store.data);
    agents.value = list.data.payload || [];
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const hire = async template => {
  if (hiringKey.value) return;
  hiringKey.value = template.key;
  try {
    const { data } = await CrmAiAgentStoreAPI.hire(template.key);
    apply(data);
    useAlert(t('CRM_AI_STORE.HIRED', { name: template.name }));
  } catch (error) {
    useAlert(error?.response?.data?.message || t('CRM_AI_STORE.HIRE_ERROR'));
  } finally {
    hiringKey.value = '';
  }
};

const configure = agentId =>
  router.push(accountScopedRoute(ROUTES.EDIT, { agentId }));

const askTemplate = template => {
  working.value = { ...template.agent, example: template.example };
};

const back = () => {
  working.value = null;
  isCreating.value = false;
};

onMounted(load);
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_AI_STORE.TITLE')"
    :description="t('CRM_AI_STORE.DESCRIPTION')"
  >
    <template #tabs>
      <ScreenTabs group="agents" />
    </template>

    <AiSetupWarning />

    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_AI_STORE.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_AI_STORE.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load"
      />
    </div>
    <template v-else-if="working || isCreating">
      <Button
        class="self-start"
        data-testid="store-back"
        :label="t('CRM_AI_STORE.BACK')"
        icon="i-lucide-chevron-left"
        variant="ghost"
        color="slate"
        size="sm"
        type="button"
        @click="back"
      />
      <AgentWork v-if="working" :key="working.id" :agent="working" />
      <AgentInterview v-else :providers="providers" @created="configure" />
    </template>
    <template v-else>
      <div class="flex flex-col min-w-0 gap-1">
        <p
          class="mb-0 text-sm font-medium text-n-slate-12"
          data-testid="store-count"
        >
          {{
            t('CRM_AI_STORE.COUNT', {
              hired: hiredCount,
              total: templates.length,
            })
          }}
        </p>
        <p class="mb-0 text-sm break-words text-n-slate-11">
          {{ t('CRM_AI_STORE.COST') }}
        </p>
        <p
          v-if="!providers.length"
          class="px-3 py-2 mb-0 text-sm break-words rounded-xl bg-n-amber-3 text-n-amber-11"
          data-testid="store-need-key"
        >
          {{ t('CRM_AI_STORE.NEED_KEY') }}
        </p>
      </div>

      <section
        v-for="area in areas"
        :key="area.id"
        class="flex flex-col min-w-0 gap-2"
      >
        <h2 class="mb-0 text-heading-3 text-n-slate-12">
          {{ areaTitle(area.id) }}
        </h2>
        <ul
          class="grid grid-cols-1 gap-3 p-0 m-0 list-none sm:grid-cols-2 lg:grid-cols-3"
        >
          <li
            v-for="template in area.items"
            :key="template.key"
            class="flex flex-col min-w-0 gap-3 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak bg-n-solid-1"
            :data-testid="`store-card-${template.key}`"
          >
            <div class="flex flex-col min-w-0 gap-1">
              <div class="flex flex-wrap items-center gap-2">
                <h3
                  class="min-w-0 mb-0 text-sm font-medium [overflow-wrap:anywhere] text-n-slate-12"
                >
                  {{ template.agent?.name || template.name }}
                </h3>
                <span
                  v-if="template.agent"
                  class="px-2 py-0.5 text-xs rounded-full bg-n-teal-3 text-n-teal-11"
                >
                  {{ t('CRM_AI_STORE.IN_TEAM') }}
                </span>
                <span
                  v-if="template.agent"
                  class="px-2 py-0.5 text-xs rounded-full bg-n-slate-3 text-n-slate-11"
                >
                  {{
                    template.agent.enabled
                      ? t('CRM_AI_STORE.ON')
                      : t('CRM_AI_STORE.OFF')
                  }}
                </span>
              </div>
              <p class="mb-0 text-sm break-words text-n-slate-11">
                {{ template.tagline }}
              </p>
            </div>
            <ul
              class="flex flex-wrap gap-1.5 p-0 m-0 list-none"
              :aria-label="t('CRM_AI_STORE.SKILLS')"
            >
              <li
                v-for="skill in template.skills"
                :key="skill"
                class="min-w-0 px-2 py-0.5 text-xs break-words rounded-lg bg-n-alpha-2 text-n-slate-12"
              >
                {{ skill }}
              </li>
            </ul>
            <p class="mb-0 text-xs break-words text-n-slate-11">
              {{ template.note }}
            </p>
            <div class="flex flex-wrap gap-2 mt-auto">
              <template v-if="template.agent">
                <Button
                  data-testid="store-ask"
                  :label="t('CRM_AI_STORE.ASK')"
                  icon="i-lucide-message-square"
                  size="sm"
                  type="button"
                  @click="askTemplate(template)"
                />
                <Button
                  data-testid="store-configure"
                  :label="t('CRM_AI_STORE.CONFIGURE')"
                  variant="faded"
                  color="slate"
                  size="sm"
                  type="button"
                  @click="configure(template.agent.id)"
                />
              </template>
              <Button
                v-else
                data-testid="store-hire"
                :label="t('CRM_AI_STORE.HIRE')"
                icon="i-lucide-user-plus"
                size="sm"
                type="button"
                :is-loading="hiringKey === template.key"
                :disabled="Boolean(hiringKey) || !providers.length"
                @click="hire(template)"
              />
            </div>
          </li>
        </ul>
      </section>

      <section
        class="flex flex-col items-start min-w-0 gap-2 p-4 border border-dashed rounded-xl border-n-strong"
      >
        <h2 class="mb-0 text-heading-3 text-n-slate-12">
          {{ t('CRM_AI_STORE.CREATE.TITLE') }}
        </h2>
        <p class="mb-0 text-sm break-words text-n-slate-11">
          {{ t('CRM_AI_STORE.CREATE.HELP') }}
        </p>
        <Button
          data-testid="store-create"
          :label="t('CRM_AI_STORE.CREATE.OPEN')"
          icon="i-lucide-sparkles"
          size="sm"
          type="button"
          :disabled="!providers.length"
          @click="isCreating = true"
        />
      </section>

      <section v-if="others.length" class="flex flex-col min-w-0 gap-2">
        <h2 class="mb-0 text-heading-3 text-n-slate-12">
          {{ t('CRM_AI_STORE.AREAS.OTHERS') }}
        </h2>
        <ul
          class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
        >
          <li
            v-for="agent in others"
            :key="agent.id"
            class="flex flex-wrap items-center gap-2 px-4 py-3"
            data-testid="store-other"
          >
            <span
              class="min-w-0 text-sm basis-full sm:basis-0 sm:flex-1 [overflow-wrap:anywhere] text-n-slate-12"
            >
              {{ agent.name }}
            </span>
            <Button
              data-testid="store-ask"
              :label="t('CRM_AI_STORE.ASK')"
              variant="faded"
              size="sm"
              type="button"
              @click="working = { id: agent.id, name: agent.name }"
            />
            <Button
              :label="t('CRM_AI_STORE.CONFIGURE')"
              variant="faded"
              color="slate"
              size="sm"
              type="button"
              @click="configure(agent.id)"
            />
          </li>
        </ul>
      </section>
    </template>
  </CrmPageLayout>
</template>
