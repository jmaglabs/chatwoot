<script setup>
// Comments of the posts that wait for a person: the replies the AI suggested
// and the ones it left to the team. Approving and discarding are the same of
// the Comments page; anything else is done there.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useSocialAccess } from 'dashboard/composables/useSocialAccess';
import InstagramCommentsAPI from 'dashboard/api/instagramComments';
import LastActivity from 'dashboard/components-next/listing/LastActivity.vue';
import AiSuggestion from '../../instagramComments/components/AiSuggestion.vue';
import { INSTAGRAM_COMMENTS_ROUTE } from '../../instagramComments/instagramComments.routes';

const emit = defineEmits(['count', 'failed']);

const SHOWN = 5;
const FILTERS = ['suggested', 'needs_you'];

const { t } = useI18n();
const { accountScopedRoute } = useAccount();
const { can } = usePolicy();
const { commentInboxes } = useSocialAccess();

const comments = ref([]);
const hasMore = ref(false);
const hasError = ref(false);

const waits = comment =>
  comment.needs_you || Boolean(comment.ai?.suggestion && !comment.ai.sending);

const report = () => emit('count', comments.value.length, hasMore.value);

const read = async (inbox, filter) => {
  const { data } = await InstagramCommentsAPI.get({
    inbox_id: inbox.id,
    filter,
  });
  if (data.meta.next_page) hasMore.value = true;
  return data.payload.flatMap(thread =>
    [thread, ...(thread.replies || [])].filter(waits).map(comment => ({
      ...comment,
      filter,
      inbox,
      post: thread.post,
    }))
  );
};

// Only the latest request may change the screen.
let lastRequest = 0;
const load = async () => {
  lastRequest += 1;
  const request = lastRequest;
  hasError.value = false;
  hasMore.value = false;
  try {
    const lists = await Promise.all(
      commentInboxes.value.flatMap(inbox =>
        FILTERS.map(filter => read(inbox, filter))
      )
    );
    if (request !== lastRequest) return;
    const found = new Map(lists.flat().map(comment => [comment.id, comment]));
    comments.value = [...found.values()].sort(
      (a, b) => b.commented_at - a.commented_at
    );
    report();
  } catch {
    if (request !== lastRequest) return;
    hasError.value = true;
    emit('failed');
  }
};
watch(() => commentInboxes.value.map(({ id }) => id).join(), load, {
  immediate: true,
});

const shown = computed(() => comments.value.slice(0, SHOWN));
const remove = id => {
  comments.value = comments.value.filter(comment => comment.id !== id);
  report();
};
const linkOf = comment =>
  accountScopedRoute(
    INSTAGRAM_COMMENTS_ROUTE,
    {},
    { inbox: comment.inbox.id, post: comment.post.id, filter: comment.filter }
  );
</script>

<template>
  <p v-if="hasError" role="alert" class="m-0 text-sm text-n-ruby-11">
    {{ t('NEEDS_YOU.LOAD_ERROR') }}
  </p>
  <ul v-else class="flex flex-col gap-2 p-0 m-0 list-none">
    <li
      v-for="comment in shown"
      :key="comment.id"
      class="flex flex-col min-w-0 gap-1.5 p-3 rounded-lg outline outline-1 outline-n-weak bg-n-solid-1"
      data-testid="needs-you-comment"
    >
      <div class="flex flex-wrap items-center text-xs gap-x-2 gap-y-1">
        <span class="min-w-0 text-sm font-medium break-words text-n-slate-12">
          {{
            comment.username ||
            (comment.unnamed_by_facebook
              ? t('INSTAGRAM_COMMENTS.COMMENT.UNKNOWN_FACEBOOK')
              : t('INSTAGRAM_COMMENTS.COMMENT.UNKNOWN'))
          }}
        </span>
        <span class="min-w-0 break-words text-n-slate-11">
          {{ comment.inbox_name }}
        </span>
        <LastActivity
          :time="comment.commented_at"
          class="text-n-slate-11 ms-auto"
        />
      </div>
      <p
        v-if="comment.post.caption"
        class="m-0 text-xs truncate text-n-slate-11"
      >
        {{ comment.post.caption }}
      </p>
      <p class="m-0 text-sm break-words whitespace-pre-line text-n-slate-12">
        {{ comment.text || t('INSTAGRAM_COMMENTS.COMMENT.NO_TEXT') }}
      </p>
      <AiSuggestion
        v-if="comment.ai"
        :comment-id="comment.id"
        :ai="comment.ai"
        :can-decide="can('conversation_reply')"
        @decided="remove(comment.id)"
        @refused="load"
      />
      <div class="flex flex-wrap text-sm font-medium gap-x-4 gap-y-1">
        <RouterLink
          :to="linkOf(comment)"
          class="text-n-blue-11 hover:underline"
        >
          {{ t('NEEDS_YOU.COMMENTS.OPEN') }}
        </RouterLink>
        <a
          v-if="comment.url"
          :href="comment.url"
          target="_blank"
          rel="noopener noreferrer"
          class="text-n-blue-11 hover:underline"
          data-testid="needs-you-open-facebook"
        >
          {{ t('INSTAGRAM_COMMENTS.COMMENT.OPEN_ON_FACEBOOK') }}
        </a>
      </div>
    </li>
  </ul>
</template>
