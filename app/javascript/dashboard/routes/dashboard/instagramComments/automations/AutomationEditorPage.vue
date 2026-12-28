<script setup>
// Creates or edits an automation of the comments: which posts,
// which comments, and what goes in the direct and in public.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import InstagramCommentAutomationsAPI from 'dashboard/api/instagramCommentAutomations';

import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import CrmEmptyState from '../../crm/components/CrmEmptyState.vue';
import CrmPageLayout from '../../crm/components/CrmPageLayout.vue';
import { apiErrorMessage } from '../../crm/funnels/composables/useFunnelBoard';
import { AUTOMATION_ROUTES } from '../instagramComments.routes';
import { useInstagramPosts } from '../useInstagramPosts';
import AiReplySettings from './AiReplySettings.vue';
import LinkButtons from './LinkButtons.vue';
import PostPicker from './PostPicker.vue';
import PublicReplies from './PublicReplies.vue';
import RadioOptions from './RadioOptions.vue';

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();
const {
  posts,
  inboxes,
  isFirstLoad: isLoadingPosts,
  loadError: postsError,
  syncError,
  isSyncing,
  hasMore,
  load: loadPosts,
  sync,
  loadMore,
} = useInstagramPosts();

const automationId = Number(route.params.automationId) || null;
const form = ref({
  inbox_id: '',
  name: '',
  all_posts: null,
  post_ids: [],
  match_type: null,
  once_per_post: false,
  direct_text: '',
  direct_buttons: [],
  public_replies: [],
  ai_mode: 'off',
  ai_instructions: '',
  ai_daily_limit: 50,
  ai_human_topics: ['complaint', 'price', 'offense'],
});
const isAiReady = ref(false);
const keywordsText = ref('');
const savedPosts = ref([]);
const inboxName = ref('');
const isEnabled = ref(false);
const isLoading = ref(true);
const loadError = ref('');
const saveError = ref('');
const isSaving = ref(false);

const fill = automation => {
  Object.keys(form.value).forEach(field => {
    form.value[field] = automation[field] ?? '';
  });
  keywordsText.value = automation.keywords.join(', ');
  savedPosts.value = automation.posts;
  inboxName.value = automation.inbox_name;
  isEnabled.value = automation.enabled;
};

const load = async () => {
  isLoading.value = true;
  loadError.value = '';
  try {
    const { data } = automationId
      ? await InstagramCommentAutomationsAPI.show(automationId)
      : await InstagramCommentAutomationsAPI.get();
    isAiReady.value = data.meta.ai_ready;
    if (automationId) fill(data.payload);
    await loadPosts(form.value.inbox_id || undefined);
    if (!automationId && inboxes.value.length === 1) {
      form.value.inbox_id = inboxes.value[0].id;
    }
    // Without the inboxes there is nothing to choose; when editing, the inbox is known.
    if (!automationId) loadError.value = postsError.value;
  } catch (error) {
    loadError.value = apiErrorMessage(
      error,
      t('INSTAGRAM_COMMENTS.AUTOMATIONS.LOAD_ERROR')
    );
  } finally {
    isLoading.value = false;
  }
};
load();

const chooseInbox = id => {
  form.value.inbox_id = id;
  form.value.post_ids = [];
  loadPosts(id);
};

const inboxOptions = computed(() =>
  inboxes.value.map(({ id, name }) => ({ value: id, label: name }))
);
const scopeOptions = computed(() => [
  { value: true, label: t('INSTAGRAM_COMMENTS.AUTOMATIONS.SCOPE.ALL') },
  { value: false, label: t('INSTAGRAM_COMMENTS.AUTOMATIONS.SCOPE.SOME') },
]);
const matchOptions = computed(() => [
  { value: 'any', label: t('INSTAGRAM_COMMENTS.AUTOMATIONS.MATCH.ANY') },
  {
    value: 'contains',
    label: t('INSTAGRAM_COMMENTS.AUTOMATIONS.MATCH.CONTAINS'),
    hint: t('INSTAGRAM_COMMENTS.AUTOMATIONS.MATCH.CONTAINS_HINT'),
  },
  {
    value: 'exact',
    label: t('INSTAGRAM_COMMENTS.AUTOMATIONS.MATCH.EXACT'),
    hint: t('INSTAGRAM_COMMENTS.AUTOMATIONS.MATCH.EXACT_HINT'),
  },
]);
const replyOptions = computed(() => [
  { value: 'off', label: t('INSTAGRAM_COMMENTS.AUTOMATIONS.AI.OFF') },
  {
    value: 'suggest',
    label: t('INSTAGRAM_COMMENTS.AUTOMATIONS.AI.SUGGEST'),
    hint: t('INSTAGRAM_COMMENTS.AUTOMATIONS.AI.SUGGEST_HINT'),
  },
  {
    value: 'auto',
    label: t('INSTAGRAM_COMMENTS.AUTOMATIONS.AI.AUTO'),
    hint: t('INSTAGRAM_COMMENTS.AUTOMATIONS.AI.AUTO_HINT'),
  },
]);
const limitOptions = computed(() => [
  { value: false, label: t('INSTAGRAM_COMMENTS.AUTOMATIONS.LIMIT.ONCE') },
  { value: true, label: t('INSTAGRAM_COMMENTS.AUTOMATIONS.LIMIT.PER_POST') },
]);

const missing = () => {
  const {
    inbox_id: inboxId,
    name,
    all_posts: all,
    match_type: match,
  } = form.value;
  if (!inboxId) return t('INSTAGRAM_COMMENTS.AUTOMATIONS.MISSING.INBOX');
  if (!name.trim()) return t('INSTAGRAM_COMMENTS.AUTOMATIONS.MISSING.NAME');
  if (all === null) return t('INSTAGRAM_COMMENTS.AUTOMATIONS.MISSING.SCOPE');
  return match ? '' : t('INSTAGRAM_COMMENTS.AUTOMATIONS.MISSING.MATCH');
};

const save = async () => {
  saveError.value = missing();
  if (saveError.value) return;

  isSaving.value = true;
  const attributes = {
    ...form.value,
    keywords: keywordsText.value.split(','),
  };
  try {
    if (automationId) {
      await InstagramCommentAutomationsAPI.update(automationId, attributes);
      useAlert(t('INSTAGRAM_COMMENTS.AUTOMATIONS.SAVED'));
    } else {
      await InstagramCommentAutomationsAPI.create(attributes);
      useAlert(t('INSTAGRAM_COMMENTS.AUTOMATIONS.CREATED'));
    }
    router.push(accountScopedRoute(AUTOMATION_ROUTES.LIST));
  } catch (error) {
    saveError.value = apiErrorMessage(
      error,
      t('INSTAGRAM_COMMENTS.ACTIONS.ERROR')
    );
  } finally {
    isSaving.value = false;
  }
};
</script>

<template>
  <CrmPageLayout
    :title="
      automationId
        ? t('INSTAGRAM_COMMENTS.AUTOMATIONS.EDIT')
        : t('INSTAGRAM_COMMENTS.AUTOMATIONS.NEW')
    "
    :back-url="accountScopedRoute(AUTOMATION_ROUTES.LIST)"
    :back-label="t('INSTAGRAM_COMMENTS.AUTOMATIONS.TITLE')"
  >
    <ListingState
      v-if="isLoading || loadError"
      :is-loading="isLoading"
      :error="loadError"
      @retry="load"
    />
    <CrmEmptyState
      v-else-if="!automationId && !inboxes.length"
      icon="i-lucide-message-circle"
      :title="t('INSTAGRAM_COMMENTS.NO_INBOX.TITLE')"
      :hint="t('INSTAGRAM_COMMENTS.NO_INBOX.HINT')"
    />
    <form
      v-else
      class="flex flex-col max-w-2xl gap-8"
      novalidate
      @submit.prevent="save"
    >
      <section class="flex flex-col gap-4">
        <Input
          v-model="form.name"
          :label="t('INSTAGRAM_COMMENTS.AUTOMATIONS.NAME')"
          :placeholder="t('INSTAGRAM_COMMENTS.AUTOMATIONS.NAME_PLACEHOLDER')"
          maxlength="100"
        />
        <p v-if="automationId" class="mb-0 text-sm text-n-slate-11">
          {{
            t('INSTAGRAM_COMMENTS.AUTOMATIONS.INBOX_FIXED', { name: inboxName })
          }}
        </p>
        <label
          v-else-if="inboxes.length > 1"
          class="flex flex-col gap-2 text-sm font-medium text-n-slate-12"
        >
          {{ t('INSTAGRAM_COMMENTS.INBOX') }}
          <Select
            :model-value="form.inbox_id"
            :options="inboxOptions"
            :placeholder="t('INSTAGRAM_COMMENTS.AUTOMATIONS.CHOOSE_INBOX')"
            class="max-w-full [&>select]:max-w-full"
            @update:model-value="chooseInbox"
          />
        </label>
      </section>

      <section v-if="form.inbox_id" class="flex flex-col gap-3">
        <RadioOptions
          v-model="form.all_posts"
          :label="t('INSTAGRAM_COMMENTS.AUTOMATIONS.SCOPE.LABEL')"
          :options="scopeOptions"
        />
        <PostPicker
          v-if="form.all_posts === false"
          v-model="form.post_ids"
          :posts="posts"
          :saved-posts="savedPosts"
          :is-loading="isLoadingPosts || isSyncing"
          :inbox-id="form.inbox_id"
          :failure="syncError || (postsError ? { text: postsError } : null)"
          :has-more="hasMore"
          @sync="sync"
          @load-more="loadMore"
        />
      </section>

      <section class="flex flex-col gap-3">
        <RadioOptions
          v-model="form.match_type"
          :label="t('INSTAGRAM_COMMENTS.AUTOMATIONS.MATCH.LABEL')"
          :options="matchOptions"
        />
        <Input
          v-if="form.match_type && form.match_type !== 'any'"
          v-model="keywordsText"
          :label="t('INSTAGRAM_COMMENTS.AUTOMATIONS.KEYWORDS')"
          :placeholder="
            t('INSTAGRAM_COMMENTS.AUTOMATIONS.KEYWORDS_PLACEHOLDER')
          "
          :message="t('INSTAGRAM_COMMENTS.AUTOMATIONS.KEYWORDS_HINT')"
        />
      </section>

      <section class="flex flex-col gap-3">
        <TextArea
          id="instagram-automation-direct"
          v-model="form.direct_text"
          :label="t('INSTAGRAM_COMMENTS.AUTOMATIONS.DIRECT.LABEL')"
          :placeholder="t('INSTAGRAM_COMMENTS.AUTOMATIONS.DIRECT.PLACEHOLDER')"
          auto-height
          min-height="6rem"
        />
        <p class="mb-0 text-xs text-n-slate-11">
          {{ t('INSTAGRAM_COMMENTS.AUTOMATIONS.USERNAME_HINT') }}
        </p>
        <LinkButtons v-model="form.direct_buttons" />
      </section>

      <section class="flex flex-col gap-3">
        <RadioOptions
          v-model="form.ai_mode"
          :label="t('INSTAGRAM_COMMENTS.AUTOMATIONS.REPLIES.LABEL')"
          :options="replyOptions"
        />
        <template v-if="form.ai_mode === 'off'">
          <p class="mb-0 text-xs text-n-slate-11">
            {{ t('INSTAGRAM_COMMENTS.AUTOMATIONS.REPLIES.HINT') }}
          </p>
          <PublicReplies v-model="form.public_replies" />
        </template>
        <AiReplySettings
          v-else
          v-model:instructions="form.ai_instructions"
          v-model:daily-limit="form.ai_daily_limit"
          v-model:human-topics="form.ai_human_topics"
          :is-ready="isAiReady"
        />
      </section>

      <RadioOptions
        v-model="form.once_per_post"
        :label="t('INSTAGRAM_COMMENTS.AUTOMATIONS.LIMIT.LABEL')"
        :options="limitOptions"
      />

      <footer class="flex flex-col items-start gap-3">
        <p v-if="saveError" role="alert" class="mb-0 text-sm text-n-ruby-11">
          {{ saveError }}
        </p>
        <p class="mb-0 text-xs text-n-slate-11">
          {{
            isEnabled
              ? t('INSTAGRAM_COMMENTS.AUTOMATIONS.SAVE_HINT_ON')
              : t('INSTAGRAM_COMMENTS.AUTOMATIONS.SAVE_HINT_OFF')
          }}
        </p>
        <Button
          type="submit"
          :label="t('INSTAGRAM_COMMENTS.AUTOMATIONS.SAVE')"
          :is-loading="isSaving"
          :disabled="isSaving"
        />
      </footer>
    </form>
  </CrmPageLayout>
</template>
