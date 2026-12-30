<script setup>
// A post made here: how it is on each network and what can still be done.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useLocale } from 'shared/composables/useLocale';
import SocialPublicationsAPI from 'dashboard/api/socialPublications';

import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import { errorText } from '../../instagramComments/errors';
import MediaPreview from './MediaPreview.vue';
import NetworkName from './NetworkName.vue';
import StatusLabel from './StatusLabel.vue';
import { GOOGLE_POSTS_ROUTES } from '../../googleBusiness/googleBusiness.routes';
import GooglePostFacts from './GooglePostFacts.vue';
import { formatTime } from '../calendar';
import { isGooglePost, shownOnGoogle } from '../googlePost';
import { SOCIAL_ROUTES } from '../social.routes';
import { mentionsText } from '../stories/mentions';
import { isStory, linkOf } from '../stories/story';

const props = defineProps({
  timezone: { type: String, required: true },
});
const emit = defineEmits(['changed']);

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();
const { resolvedLocale } = useLocale();

const dialog = ref(null);
const confirmDialog = ref(null);
const publication = ref(null);
const question = ref({}); // what is asked before: { title, hint, label, type, action }
const isBusy = ref(false);

const is = (...statuses) => statuses.includes(publication.value.status);
const isWaiting = computed(() => is('draft', 'scheduled'));
const hasFailed = computed(() =>
  publication.value.targets.some(({ status }) => status === 'failed')
);
// A draft keeps whatever was typed as a link.
const address = computed(() => {
  const { link } = publication.value;
  return /^https?:\/\//i.test(link) ? link : undefined;
});
const canRetry = computed(() => is('failed') && hasFailed.value);
const networks = computed(() =>
  publication.value.targets.map(({ label }) => label).join(', ')
);
const time = computed(() => {
  const { published_at: publishedAt, scheduled_at: scheduledAt } =
    publication.value;
  const at = (is('published') && publishedAt) || scheduledAt;
  return at && formatTime(at, resolvedLocale.value, props.timezone);
});
// The link has a place of its own here.
const googleFacts = computed(() => {
  const { topic, ...facts } = shownOnGoogle(publication.value.google_post);
  return Object.values(facts).some(Boolean) ? facts : null;
});

const text = computed(() => {
  const { caption, mentions, story_rule: rule } = publication.value;
  if (!isStory(publication.value))
    return caption || t('SOCIAL_MEDIA.POSTS.NO_CAPTION');
  return [
    rule?.name || t('SOCIAL_STORIES.STORY'),
    mentions.length &&
      t('SOCIAL_STORIES.MENTIONS_OF', { names: mentionsText(mentions) }),
  ]
    .filter(Boolean)
    .join('\n');
});
const addressOf = target =>
  isStory(publication.value) ? linkOf(target) : target.permalink;

const open = chosen => {
  publication.value = chosen;
  dialog.value.open();
};

const run = async (request, done) => {
  if (isBusy.value) return;
  isBusy.value = true;
  try {
    await request();
    confirmDialog.value.close();
    dialog.value.close();
    useAlert(done);
    emit('changed');
  } catch (error) {
    useAlert(errorText(error, t('SOCIAL_MEDIA.PUBLICATION.ERROR')));
  } finally {
    isBusy.value = false;
  }
};
const act = (action, done, params) =>
  run(
    () => SocialPublicationsAPI.act(publication.value.id, action, params),
    done
  );
const ask = asked => {
  question.value = asked;
  confirmDialog.value.open();
};

const editorOf = chosen => {
  if (isStory(chosen)) return SOCIAL_ROUTES.EDIT_STORY;
  return isGooglePost(chosen)
    ? GOOGLE_POSTS_ROUTES.EDIT
    : SOCIAL_ROUTES.EDIT_POST;
};
// In the page of Google Business, to come back to the same profile.
const edit = () => {
  const { profile } = route.query;
  dialog.value.close();
  router.push(
    accountScopedRoute(
      editorOf(publication.value),
      { publicationId: publication.value.id },
      profile ? { profile } : {}
    )
  );
};
const publish = () =>
  ask({
    title: t('SOCIAL_MEDIA.PUBLICATION.PUBLISH.TITLE'),
    hint: t('SOCIAL_MEDIA.PUBLICATION.PUBLISH.HINT', {
      networks: networks.value,
    }),
    label: t('SOCIAL_MEDIA.PUBLICATION.PUBLISH.CONFIRM'),
    action: () => act('publish', t('SOCIAL_MEDIA.PUBLICATION.ON_ITS_WAY')),
  });
const cancel = () => act('cancel', t('SOCIAL_MEDIA.PUBLICATION.CANCEL.DONE'));
const retry = () => act('retry', t('SOCIAL_MEDIA.PUBLICATION.ON_ITS_WAY'));
const sendAgain = target =>
  ask({
    title: t('SOCIAL_MEDIA.PUBLICATION.SEND_AGAIN.TITLE'),
    hint: t('SOCIAL_MEDIA.PUBLICATION.SEND_AGAIN.HINT', { name: target.name }),
    label: t('SOCIAL_MEDIA.PUBLICATION.PUBLISH.CONFIRM'),
    action: () =>
      act('retry', t('SOCIAL_MEDIA.PUBLICATION.ON_ITS_WAY'), {
        target_id: target.id,
      }),
  });
const confirmSent = target =>
  act('confirm', t('SOCIAL_MEDIA.PUBLICATION.CONFIRMED'), {
    target_id: target.id,
  });
const destroy = () =>
  ask({
    title: t('SOCIAL_MEDIA.PUBLICATION.DELETE.TITLE'),
    hint: publication.value.editable
      ? t('SOCIAL_MEDIA.PUBLICATION.DELETE.HINT')
      : t('SOCIAL_MEDIA.PUBLICATION.DELETE.HINT_SENT'),
    label: t('SOCIAL_MEDIA.PUBLICATION.DELETE.ACTION'),
    type: 'alert',
    action: () =>
      run(
        () => SocialPublicationsAPI.delete(publication.value.id),
        t('SOCIAL_MEDIA.PUBLICATION.DELETE.DONE')
      ),
  });

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialog"
    width="lg"
    overflow-y-auto
    :show-cancel-button="false"
    :show-confirm-button="false"
  >
    <div
      v-if="publication"
      class="flex flex-col gap-4"
      data-testid="publication-details"
    >
      <div class="flex items-center gap-3 text-sm text-n-slate-11">
        <StatusLabel
          :status="publication.status"
          :kind="publication.kind"
          class="shrink-0"
        />
        <span v-if="time" class="min-w-0">{{ time }}</span>
        <Button
          type="button"
          icon="i-lucide-x"
          size="sm"
          color="slate"
          variant="ghost"
          class="ms-auto shrink-0"
          :aria-label="t('SOCIAL_MEDIA.POSTS.CLOSE')"
          @click="dialog.close()"
        />
      </div>

      <ul
        v-if="publication.files.length"
        class="flex gap-2 p-0 m-0 overflow-x-auto list-none"
      >
        <li v-for="file in publication.files" :key="file.id" class="shrink-0">
          <MediaPreview :file="file" class="rounded-lg size-24" />
        </li>
      </ul>
      <p
        class="mb-0 overflow-y-auto text-sm break-words whitespace-pre-line text-n-slate-12 max-h-60 shrink-0"
      >
        {{ text }}
      </p>
      <GooglePostFacts v-if="googleFacts" :post="googleFacts" />
      <a
        v-if="publication.link"
        :href="address"
        target="_blank"
        rel="noopener noreferrer"
        class="text-sm [overflow-wrap:anywhere]"
        :class="address ? 'text-n-blue-11' : 'text-n-slate-11'"
      >
        {{ publication.link }}
      </a>

      <ul class="flex flex-col p-0 m-0 list-none divide-y divide-n-weak">
        <li
          v-for="target in publication.targets"
          :key="target.id"
          class="flex flex-col gap-2 py-3 text-sm"
          data-testid="publication-target"
        >
          <div class="flex flex-wrap items-center gap-x-3 gap-y-1">
            <NetworkName :network="target.network" class="text-n-slate-12" />
            <span
              v-if="target.account"
              class="text-n-slate-11 [overflow-wrap:anywhere]"
            >
              {{ target.account }}
            </span>
            <StatusLabel
              v-if="target.status !== 'waiting'"
              :status="target.status"
              :kind="publication.kind"
            />
            <a
              v-if="addressOf(target)"
              :href="addressOf(target)"
              target="_blank"
              rel="noopener noreferrer"
              class="inline-flex items-center gap-1 text-n-blue-11"
            >
              <span class="i-lucide-external-link size-3.5 shrink-0" />
              {{
                isStory(publication)
                  ? t('SOCIAL_STORIES.HISTORY.SEE')
                  : t('SOCIAL_MEDIA.PUBLICATION.SEE')
              }}
            </a>
          </div>
          <template v-if="target.error">
            <p class="mb-0 font-medium break-words text-n-slate-12">
              {{ target.error.title }}
            </p>
            <p class="mb-0 break-words text-n-slate-11">
              {{ target.error.help }}
            </p>
          </template>
          <div
            v-if="target.status === 'unconfirmed' && is('failed')"
            class="flex flex-wrap gap-2"
          >
            <Button
              type="button"
              size="sm"
              :label="t('SOCIAL_MEDIA.PUBLICATION.IS_OUT')"
              :disabled="isBusy"
              data-testid="confirm-sent"
              @click="confirmSent(target)"
            />
            <Button
              type="button"
              size="sm"
              color="slate"
              variant="faded"
              :label="t('SOCIAL_MEDIA.PUBLICATION.SEND_AGAIN.ACTION')"
              :disabled="isBusy"
              data-testid="send-again"
              @click="sendAgain(target)"
            />
          </div>
        </li>
      </ul>

      <div class="flex flex-wrap gap-2">
        <Button
          v-if="canRetry"
          type="button"
          size="sm"
          icon="i-lucide-rotate-cw"
          :label="t('SOCIAL_MEDIA.PUBLICATION.RETRY')"
          :disabled="isBusy"
          data-testid="retry-publication"
          @click="retry"
        />
        <Button
          v-if="publication.editable"
          type="button"
          size="sm"
          icon="i-lucide-pencil"
          :color="canRetry ? 'slate' : 'blue'"
          :variant="canRetry ? 'faded' : 'solid'"
          :label="t('SOCIAL_MEDIA.PUBLICATION.EDIT')"
          data-testid="edit-publication"
          @click="edit"
        />
        <Button
          v-if="isWaiting"
          type="button"
          size="sm"
          color="slate"
          variant="faded"
          icon="i-lucide-send"
          :label="t('SOCIAL_MEDIA.PUBLICATION.PUBLISH.ACTION')"
          data-testid="publish-now"
          @click="publish"
        />
        <Button
          v-if="is('scheduled')"
          type="button"
          size="sm"
          color="slate"
          variant="faded"
          icon="i-lucide-calendar-x"
          :label="t('SOCIAL_MEDIA.PUBLICATION.CANCEL.ACTION')"
          :disabled="isBusy"
          data-testid="cancel-publication"
          @click="cancel"
        />
        <Button
          v-if="is('draft', 'scheduled', 'failed')"
          type="button"
          size="sm"
          color="ruby"
          variant="faded"
          icon="i-lucide-trash-2"
          :label="t('SOCIAL_MEDIA.PUBLICATION.DELETE.ACTION')"
          data-testid="delete-publication"
          @click="destroy"
        />
      </div>
    </div>
  </Dialog>

  <Dialog
    ref="confirmDialog"
    width="md"
    :type="question.type"
    :title="question.title"
    :description="question.hint"
    :confirm-button-label="question.label"
    :is-loading="isBusy"
    @confirm="question.action()"
  />
</template>
