<script setup>
// Each comment an automation answered, tried to answer or is waiting to answer.
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import InstagramCommentAutomationsAPI from 'dashboard/api/instagramCommentAutomations';

import Button from 'dashboard/components-next/button/Button.vue';
import LastActivity from 'dashboard/components-next/listing/LastActivity.vue';
import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import CrmPageLayout from '../../crm/components/CrmPageLayout.vue';
import { AUTOMATION_ROUTES } from '../instagramComments.routes';

const STATUS_CLASSES = {
  done: 'text-n-teal-11',
  failed: 'text-n-ruby-11',
  waiting: 'text-n-amber-11',
  to_approve: 'text-n-amber-11',
  for_team: 'text-n-slate-11',
};

const { t } = useI18n();
const route = useRoute();
const { accountScopedRoute } = useAccount();

const name = ref('');
const runs = ref([]);
const nextPage = ref(1);
const isLoading = ref(false);
const loadError = ref('');

const loadMore = async () => {
  const { automationId } = route.params;
  isLoading.value = true;
  loadError.value = '';
  try {
    const [page, automation] = await Promise.all([
      InstagramCommentAutomationsAPI.runs(automationId, {
        page: nextPage.value,
      }),
      name.value ? null : InstagramCommentAutomationsAPI.show(automationId),
    ]);
    if (automation) name.value = automation.data.payload.name;
    // What came in between pushes the older ones to the next page.
    const shown = runs.value.map(({ id }) => id);
    runs.value = [
      ...runs.value,
      ...page.data.payload.filter(({ id }) => !shown.includes(id)),
    ];
    nextPage.value = page.data.meta.next_page;
  } catch {
    loadError.value = t('INSTAGRAM_COMMENTS.AUTOMATIONS.HISTORY.LOAD_ERROR');
  } finally {
    isLoading.value = false;
  }
};
loadMore();

const statusLabel = status =>
  t(`INSTAGRAM_COMMENTS.AUTOMATIONS.HISTORY.STATUS.${status.toUpperCase()}`);
</script>

<template>
  <CrmPageLayout
    :title="t('INSTAGRAM_COMMENTS.AUTOMATIONS.HISTORY.TITLE')"
    :description="name"
    :back-url="accountScopedRoute(AUTOMATION_ROUTES.LIST)"
    :back-label="t('INSTAGRAM_COMMENTS.AUTOMATIONS.TITLE')"
  >
    <ListingState
      v-if="!runs.length"
      :is-loading="isLoading"
      :error="loadError"
      :message="t('INSTAGRAM_COMMENTS.AUTOMATIONS.HISTORY.EMPTY')"
      @retry="loadMore"
    />
    <template v-else>
      <ul
        class="flex flex-col p-0 m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <li
          v-for="run in runs"
          :key="run.id"
          class="flex flex-col gap-1 px-4 py-3"
          data-testid="automation-run"
        >
          <span
            class="flex flex-wrap items-center text-xs gap-x-3 gap-y-1 text-n-slate-11"
          >
            <span
              class="text-sm font-medium min-w-0 break-words text-n-slate-12"
            >
              {{
                run.profile_url
                  ? `@${run.username}`
                  : run.username ||
                    (run.unnamed_by_facebook
                      ? t('INSTAGRAM_COMMENTS.COMMENT.UNKNOWN_FACEBOOK')
                      : t('INSTAGRAM_COMMENTS.COMMENT.UNKNOWN'))
              }}
            </span>
            <LastActivity :time="run.created_at" />
            <span :class="STATUS_CLASSES[run.status]">
              {{ statusLabel(run.status) }}
            </span>
          </span>
          <span class="text-sm break-words text-n-slate-12">
            {{ run.text || t('INSTAGRAM_COMMENTS.COMMENT.NO_TEXT') }}
          </span>
          <span class="text-xs break-words text-n-slate-11 line-clamp-1">
            {{
              t('INSTAGRAM_COMMENTS.AUTOMATIONS.HISTORY.POST', {
                caption:
                  run.post.caption || t('INSTAGRAM_COMMENTS.POSTS.NO_CAPTION'),
              })
            }}
          </span>
          <span
            v-if="run.ai_reply"
            class="text-sm break-words whitespace-pre-line text-n-slate-11"
          >
            {{
              t('INSTAGRAM_COMMENTS.AUTOMATIONS.HISTORY.AI_REPLY', {
                text: run.ai_reply,
              })
            }}
          </span>
          <span
            v-if="run.error"
            class="text-sm break-words"
            :class="STATUS_CLASSES[run.status]"
          >
            {{ run.error }}
          </span>
          <span
            class="flex flex-wrap items-center text-xs gap-x-3 gap-y-1 text-n-slate-11"
          >
            <span v-if="run.direct_sent">
              {{ t('INSTAGRAM_COMMENTS.AUTOMATIONS.HISTORY.DIRECT_SENT') }}
            </span>
            <span v-if="run.public_replied">
              {{ t('INSTAGRAM_COMMENTS.AUTOMATIONS.HISTORY.PUBLIC_REPLIED') }}
            </span>
            <RouterLink
              v-if="run.conversation_id"
              :to="
                accountScopedRoute('inbox_conversation', {
                  conversation_id: run.conversation_id,
                })
              "
              class="text-n-blue-11 hover:underline"
            >
              {{ t('INSTAGRAM_COMMENTS.COMMENT.OPEN_CONVERSATION') }}
            </RouterLink>
            <a
              v-if="run.url"
              :href="run.url"
              target="_blank"
              rel="noopener noreferrer"
              class="text-n-blue-11 hover:underline"
            >
              {{ t('INSTAGRAM_COMMENTS.COMMENT.OPEN_ON_FACEBOOK') }}
            </a>
          </span>
        </li>
      </ul>
      <p v-if="loadError" role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ loadError }}
      </p>
      <Button
        v-if="nextPage"
        type="button"
        size="sm"
        variant="faded"
        color="slate"
        class="self-center"
        :label="t('INSTAGRAM_COMMENTS.LOAD_MORE')"
        :is-loading="isLoading"
        :disabled="isLoading"
        data-testid="more-runs"
        @click="loadMore"
      />
    </template>
  </CrmPageLayout>
</template>
