<script setup>
import { computed, reactive } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import { ASSISTANT_LIMITS } from './helpers';

// The proposal of the assistant, for the administrator to review: every fact,
// article and field of the agent can be changed or removed before creating.
const props = defineProps({
  proposal: { type: Object, required: true },
  isSaving: { type: Boolean, default: false },
});
const emit = defineEmits(['back', 'create']);

const { t } = useI18n();

const form = reactive({
  facts: [...(props.proposal.facts || [])],
  articles: (props.proposal.articles || []).map(article => ({ ...article })),
  agent: {
    name: props.proposal.agent?.name || '',
    instructions: props.proposal.agent?.instructions || '',
    handoff_message: props.proposal.agent?.handoff_message || '',
  },
});

const payload = computed(() => ({
  facts: form.facts.map(fact => fact.trim()).filter(Boolean),
  articles: form.articles
    .map(article => ({
      title: article.title.trim(),
      content: article.content.trim(),
    }))
    .filter(article => article.title || article.content),
  agent: {
    name: form.agent.name.trim(),
    instructions: form.agent.instructions.trim(),
    handoff_message: form.agent.handoff_message.trim(),
  },
}));

const canCreate = computed(
  () =>
    Boolean(payload.value.agent.name) &&
    payload.value.articles.every(article => article.title && article.content)
);

const addFact = () => form.facts.push('');
const removeFact = index => form.facts.splice(index, 1);
const addArticle = () => form.articles.push({ title: '', content: '' });
const removeArticle = index => form.articles.splice(index, 1);

const create = () => {
  if (!canCreate.value || props.isSaving) return;
  emit('create', payload.value);
};
</script>

<template>
  <div class="flex flex-col gap-4" data-testid="setup-proposal">
    <div class="flex flex-col gap-1 min-w-0">
      <h3 class="mb-0 text-heading-3 text-n-slate-12 break-words">
        {{ t('CRM_SETUP.PROPOSAL.TITLE') }}
      </h3>
      <p class="mb-0 text-body-main text-n-slate-11 break-words">
        {{ t('CRM_SETUP.PROPOSAL.HELP') }}
      </p>
    </div>

    <section
      class="flex flex-col gap-3 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
    >
      <h4 class="mb-0 text-heading-3 text-n-slate-12 break-words">
        {{ t('CRM_SETUP.PROPOSAL.FACTS_TITLE') }}
      </h4>
      <p class="mb-0 text-body-main text-n-slate-11 break-words">
        {{ t('CRM_SETUP.PROPOSAL.FACTS_HELP') }}
      </p>
      <p
        v-if="!form.facts.length"
        class="mb-0 text-body-main text-n-slate-11 break-words"
      >
        {{ t('CRM_SETUP.PROPOSAL.EMPTY') }}
      </p>
      <div
        v-for="(fact, index) in form.facts"
        :key="`fact-${index}`"
        class="flex flex-col gap-1 min-w-0"
        data-testid="setup-proposal-fact"
      >
        <TextArea
          v-model="form.facts[index]"
          :max-length="ASSISTANT_LIMITS.FACT"
          auto-height
          min-height="2.5rem"
          max-height="8rem"
        />
        <div>
          <Button
            :label="t('CRM_SETUP.PROPOSAL.REMOVE')"
            icon="i-lucide-trash-2"
            ruby
            ghost
            xs
            type="button"
            @click="removeFact(index)"
          />
        </div>
      </div>
      <div v-if="form.facts.length < ASSISTANT_LIMITS.FACTS">
        <Button
          data-testid="setup-proposal-add-fact"
          :label="t('CRM_SETUP.PROPOSAL.ADD_FACT')"
          icon="i-lucide-plus"
          slate
          faded
          sm
          type="button"
          @click="addFact"
        />
      </div>
    </section>

    <section
      class="flex flex-col gap-3 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
    >
      <h4 class="mb-0 text-heading-3 text-n-slate-12 break-words">
        {{ t('CRM_SETUP.PROPOSAL.ARTICLES_TITLE') }}
      </h4>
      <p class="mb-0 text-body-main text-n-slate-11 break-words">
        {{ t('CRM_SETUP.PROPOSAL.ARTICLES_HELP') }}
      </p>
      <p
        v-if="!form.articles.length"
        class="mb-0 text-body-main text-n-slate-11 break-words"
      >
        {{ t('CRM_SETUP.PROPOSAL.EMPTY') }}
      </p>
      <div
        v-for="(article, index) in form.articles"
        :key="`article-${index}`"
        class="flex flex-col gap-2 min-w-0 pb-3 border-b border-n-weak last:border-b-0 last:pb-0"
        data-testid="setup-proposal-article"
      >
        <Input
          v-model="article.title"
          :label="t('CRM_SETUP.PROPOSAL.ARTICLE_TITLE')"
          :maxlength="ASSISTANT_LIMITS.ARTICLE_TITLE"
        />
        <TextArea
          v-model="article.content"
          :label="t('CRM_SETUP.PROPOSAL.ARTICLE_CONTENT')"
          :max-length="ASSISTANT_LIMITS.ARTICLE"
          auto-height
          min-height="5rem"
          max-height="16rem"
        />
        <div>
          <Button
            :label="t('CRM_SETUP.PROPOSAL.REMOVE')"
            icon="i-lucide-trash-2"
            ruby
            ghost
            xs
            type="button"
            @click="removeArticle(index)"
          />
        </div>
      </div>
      <div v-if="form.articles.length < ASSISTANT_LIMITS.ARTICLES">
        <Button
          data-testid="setup-proposal-add-article"
          :label="t('CRM_SETUP.PROPOSAL.ADD_ARTICLE')"
          icon="i-lucide-plus"
          slate
          faded
          sm
          type="button"
          @click="addArticle"
        />
      </div>
    </section>

    <section
      class="flex flex-col gap-3 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
    >
      <h4 class="mb-0 text-heading-3 text-n-slate-12 break-words">
        {{ t('CRM_SETUP.PROPOSAL.AGENT_TITLE') }}
      </h4>
      <Input
        v-model="form.agent.name"
        data-testid="setup-proposal-agent-name"
        :label="t('CRM_SETUP.PROPOSAL.AGENT_NAME')"
        :maxlength="ASSISTANT_LIMITS.NAME"
      />
      <TextArea
        v-model="form.agent.instructions"
        :label="t('CRM_SETUP.PROPOSAL.AGENT_INSTRUCTIONS')"
        :max-length="ASSISTANT_LIMITS.INSTRUCTIONS"
        auto-height
        min-height="8rem"
        max-height="24rem"
      />
      <TextArea
        v-model="form.agent.handoff_message"
        :label="t('CRM_SETUP.PROPOSAL.AGENT_HANDOFF')"
        :max-length="ASSISTANT_LIMITS.HANDOFF_MESSAGE"
        auto-height
        min-height="3rem"
        max-height="10rem"
      />
      <p
        class="px-4 py-3 mb-0 rounded-xl bg-n-alpha-2 text-n-slate-11 text-body-main break-words"
      >
        {{ t('CRM_SETUP.PROPOSAL.AGENT_OFF') }}
      </p>
    </section>

    <div class="flex flex-wrap items-center justify-between gap-2">
      <Button
        data-testid="setup-proposal-back"
        :label="t('CRM_SETUP.PROPOSAL.BACK')"
        icon="i-lucide-message-circle"
        slate
        faded
        sm
        type="button"
        :disabled="isSaving"
        @click="emit('back')"
      />
      <Button
        data-testid="setup-proposal-create"
        :label="t('CRM_SETUP.PROPOSAL.CREATE')"
        icon="i-lucide-check"
        sm
        type="button"
        :is-loading="isSaving"
        :disabled="!canCreate || isSaving"
        @click="create"
      />
    </div>
  </div>
</template>
