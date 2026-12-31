<script setup>
// The Relacionamento of the Equipe de IA: how the AI writes the public replies
// of "Responder todos com IA" in the comments. One per account; the model is the main one of the
// account (Configurações > IA > Geral), with its reserves.
import { computed, onMounted, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import CrmCommentAgentAPI from 'dashboard/api/crmCommentAgent';
import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import AiAgentKnowledge from '../components/AiAgentKnowledge.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import { aiProblemText } from '../../../googleBusiness/aiProblem';
import { AI_SETTINGS_ROUTE, apiErrorMessage, toggledIds } from '../helpers';
import { ROUTES as AI_TEAM_ROUTES } from '../../aiTeam/helpers';

const MAX_INSTRUCTIONS = 4000;
const MAX_TEST = 1000;
const FIELDS = [
  'instructions',
  'team_topics',
  'knowledge_scope',
  'knowledge_item_ids',
  'knowledge_file_ids',
];

const { t } = useI18n();
const TOPIC_LABELS = {
  complaint: () => t('CRM_AI_AGENTS.COMMENTS.TOPICS.COMPLAINT'),
  price: () => t('CRM_AI_AGENTS.COMMENTS.TOPICS.PRICE'),
};
const { accountScopedRoute } = useAccount();
const { isAdmin } = useAdmin();

const agent = ref(null);
const form = ref({
  instructions: '',
  team_topics: [],
  knowledge_scope: 'all',
  knowledge_item_ids: [],
  knowledge_file_ids: [],
});
const hasError = ref(false);
const busy = ref('');
const errorMessage = ref('');
const test = reactive({ text: '', result: null, error: '' });

const settingsOf = source =>
  Object.fromEntries(
    FIELDS.map(field => [
      field,
      Array.isArray(source[field]) ? [...source[field]] : source[field] || '',
    ])
  );
const hasChanges = computed(
  () =>
    Boolean(agent.value) &&
    JSON.stringify(settingsOf(form.value)) !==
      JSON.stringify(settingsOf(agent.value))
);
const problem = computed(() =>
  aiProblemText(t, agent.value?.problem, isAdmin.value)
);

const load = async () => {
  hasError.value = false;
  try {
    const { data } = await CrmCommentAgentAPI.show();
    agent.value = data.payload;
    form.value = settingsOf(data.payload);
  } catch {
    hasError.value = true;
  }
};

const request = async (name, action) => {
  busy.value = name;
  errorMessage.value = '';
  try {
    const { data } = await action();
    agent.value = data.payload;
    return true;
  } catch (error) {
    errorMessage.value = apiErrorMessage(
      error,
      t('CRM_AI_AGENTS.GENERIC_ERROR')
    );
    return false;
  } finally {
    busy.value = '';
  }
};

// The switch is saved by itself, like the one of the other agents.
const toggleEnabled = async enabled => {
  const worked = await request('toggle', () =>
    CrmCommentAgentAPI.save({ enabled })
  );
  if (!worked) return;
  useAlert(
    enabled
      ? t('CRM_AI_AGENTS.STATUS.TURNED_ON')
      : t('CRM_AI_AGENTS.STATUS.TURNED_OFF')
  );
};

const save = async () => {
  const worked = await request('save', () =>
    CrmCommentAgentAPI.save(settingsOf(form.value))
  );
  if (!worked) return;
  form.value = settingsOf(agent.value);
  useAlert(t('CRM_AI_AGENTS.COMMENTS.SAVED'));
};

const setTopic = (topic, checked) => {
  form.value.team_topics = toggledIds(form.value.team_topics, topic, checked);
};

const runTest = async () => {
  if (!test.text.trim() || busy.value) return;
  busy.value = 'test';
  test.result = null;
  test.error = '';
  try {
    const { data } = await CrmCommentAgentAPI.test({
      ...settingsOf(form.value),
      text: test.text.trim(),
    });
    test.result = data.payload;
  } catch (error) {
    test.error = apiErrorMessage(error, t('CRM_AI_AGENTS.GENERIC_ERROR'));
  } finally {
    busy.value = '';
  }
};

onMounted(load);

const fieldClass =
  'w-full px-3 py-2 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12 focus:outline-none focus:border-n-brand';
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_AI_AGENTS.COMMENTS.NAME')"
    :description="t('CRM_AI_AGENTS.COMMENTS.DESCRIPTION')"
    :back-url="accountScopedRoute(AI_TEAM_ROUTES.SETTINGS)"
    :back-label="t('CRM_AI_TEAM.HEADER.TITLE')"
  >
    <div v-if="hasError" class="flex flex-col items-center gap-3 py-10">
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_AI_AGENTS.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_AI_AGENTS.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load"
      />
    </div>
    <div v-else-if="!agent" class="flex justify-center py-10">
      <Spinner />
    </div>
    <template v-else>
      <div
        class="flex items-start gap-3 px-4 py-3 border rounded-xl border-n-weak"
      >
        <Switch
          data-testid="comment-agent-enabled"
          class="mt-0.5"
          :model-value="agent.enabled"
          :disabled="Boolean(busy)"
          :aria-label="
            t('CRM_AI_AGENTS.STATUS.SWITCH', {
              name: t('CRM_AI_AGENTS.COMMENTS.NAME'),
            })
          "
          @update:model-value="toggleEnabled"
        />
        <span class="flex flex-col min-w-0 gap-1">
          <span
            data-testid="comment-agent-state"
            class="text-sm break-words text-n-slate-12"
          >
            {{
              agent.enabled
                ? t('CRM_AI_AGENTS.COMMENTS.ON')
                : t('CRM_AI_AGENTS.COMMENTS.OFF')
            }}
          </span>
          <span class="text-xs break-words text-n-slate-11">
            {{
              agent.model
                ? t('CRM_AI_AGENTS.COMMENTS.MODEL', { model: agent.model })
                : t('CRM_AI_AGENTS.COMMENTS.NO_MODEL')
            }}
          </span>
          <RouterLink
            v-if="isAdmin"
            :to="accountScopedRoute(AI_SETTINGS_ROUTE)"
            class="self-start text-xs underline text-n-blue-11"
          >
            {{ t('CRM_AI_AGENTS.COMMENTS.AI_SETTINGS') }}
          </RouterLink>
        </span>
      </div>
      <p
        v-if="problem"
        role="status"
        data-testid="comment-agent-problem"
        class="px-4 py-3 mb-0 text-sm break-words rounded-xl bg-n-amber-3 text-n-amber-12"
      >
        {{ problem }}
      </p>

      <form class="flex flex-col gap-6" @submit.prevent="save">
        <label class="flex flex-col gap-1 text-sm text-n-slate-12">
          {{ t('CRM_AI_AGENTS.COMMENTS.INSTRUCTIONS') }}
          <textarea
            v-model="form.instructions"
            data-testid="comment-agent-instructions"
            rows="6"
            :maxlength="MAX_INSTRUCTIONS"
            :placeholder="t('CRM_AI_AGENTS.COMMENTS.INSTRUCTIONS_PLACEHOLDER')"
            :class="fieldClass"
          />
          <span class="text-xs text-end text-n-slate-11">
            {{ form.instructions.length }} / {{ MAX_INSTRUCTIONS }}
          </span>
        </label>

        <fieldset class="flex flex-col min-w-0 gap-2 p-0 m-0 border-0">
          <legend class="mb-1 text-sm font-medium text-n-slate-12">
            {{ t('CRM_AI_AGENTS.COMMENTS.TOPICS.TITLE') }}
          </legend>
          <p class="mb-0 text-xs break-words text-n-slate-11">
            {{ t('CRM_AI_AGENTS.COMMENTS.TOPICS.ALWAYS') }}
          </p>
          <label
            v-for="(label, topic) in TOPIC_LABELS"
            :key="topic"
            class="flex items-start gap-3 text-sm cursor-pointer text-n-slate-12"
          >
            <Checkbox
              class="mt-0.5 shrink-0"
              :data-testid="`comment-agent-topic-${topic}`"
              :model-value="form.team_topics.includes(topic)"
              @update:model-value="checked => setTopic(topic, checked)"
            />
            <span class="min-w-0 break-words">{{ label() }}</span>
          </label>
        </fieldset>

        <AiAgentKnowledge
          v-model="form"
          :help="t('CRM_AI_AGENTS.COMMENTS.KNOWLEDGE_HELP')"
        />

        <section
          class="flex flex-col gap-2 p-4 border rounded-xl border-n-weak"
        >
          <h2 class="mb-0 text-sm font-medium text-n-slate-12">
            {{ t('CRM_AI_AGENTS.COMMENTS.TEST.TITLE') }}
          </h2>
          <p class="mb-0 text-xs break-words text-n-slate-11">
            {{ t('CRM_AI_AGENTS.COMMENTS.TEST.HELP') }}
          </p>
          <textarea
            v-model="test.text"
            data-testid="comment-agent-test-text"
            rows="2"
            :maxlength="MAX_TEST"
            :placeholder="t('CRM_AI_AGENTS.COMMENTS.TEST.PLACEHOLDER')"
            :aria-label="t('CRM_AI_AGENTS.COMMENTS.TEST.PLACEHOLDER')"
            :class="fieldClass"
          />
          <Button
            data-testid="comment-agent-test"
            :label="t('CRM_AI_AGENTS.COMMENTS.TEST.RUN')"
            variant="faded"
            color="slate"
            size="sm"
            type="button"
            class="self-start"
            :is-loading="busy === 'test'"
            :disabled="Boolean(busy) || !test.text.trim()"
            @click="runTest"
          />
          <div
            v-if="test.result"
            role="status"
            data-testid="comment-agent-test-result"
            class="flex flex-col gap-1 px-3 py-2 text-sm rounded-lg break-words"
            :class="
              test.result.reply
                ? 'bg-n-alpha-2 text-n-slate-12'
                : 'bg-n-amber-3 text-n-amber-12'
            "
          >
            <template v-if="test.result.reply">
              <span class="text-xs text-n-slate-11">
                {{ t('CRM_AI_AGENTS.COMMENTS.TEST.REPLY') }}
              </span>
              <span class="whitespace-pre-line">{{ test.result.reply }}</span>
            </template>
            <span v-else>
              {{
                test.result.note ||
                aiProblemText(t, test.result.problem, isAdmin)
              }}
            </span>
          </div>
          <p
            v-if="test.error"
            role="alert"
            class="mb-0 text-sm break-words text-n-ruby-11"
          >
            {{ test.error }}
          </p>
        </section>

        <!-- Reaches the edge of the screen, past the padding of the page, and on
             phones leaves the corner to the floating menu button. -->
        <div
          class="sticky z-10 flex flex-col gap-2 py-3 -bottom-24 md:-bottom-8 ps-16 md:ps-0 border-t border-n-weak bg-n-surface-1"
        >
          <p
            v-if="errorMessage"
            role="alert"
            data-testid="comment-agent-error"
            class="mb-0 text-sm break-words text-n-ruby-11"
          >
            {{ errorMessage }}
          </p>
          <Button
            data-testid="comment-agent-save"
            :label="t('CRM_AI_AGENTS.COMMENTS.SAVE')"
            type="submit"
            size="sm"
            class="self-start"
            :is-loading="busy === 'save'"
            :disabled="Boolean(busy) || !hasChanges"
          />
        </div>
      </form>
    </template>
  </CrmPageLayout>
</template>
