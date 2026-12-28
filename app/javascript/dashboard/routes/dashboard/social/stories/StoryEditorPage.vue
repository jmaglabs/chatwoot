<script setup>
// "Novo story", and the change of one that is not out yet.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import SocialPublicationsAPI from 'dashboard/api/socialPublications';

import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import CrmPageLayout from '../../crm/components/CrmPageLayout.vue';
import LeaveGuard from '../components/LeaveGuard.vue';
import MediaPicker from '../components/MediaPicker.vue';
import NetworkChoice from '../components/NetworkChoice.vue';
import WhenChoice from '../components/WhenChoice.vue';
import StoryLook from './StoryLook.vue';
import StoryPreview from './StoryPreview.vue';
import { clockIn, nextHourIn } from '../calendar';
import { mentionsText, namesIn } from './mentions';
import { SOCIAL_ROUTES } from '../social.routes';
import { useStoryEditor } from './useStoryEditor';

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const isUploading = ref(false);
const publishDialog = ref(null);
const isEditable = ref(true);
let requestId = '';

const read = async (id, { inboxIds, timezone }) => {
  requestId = globalThis.crypto?.randomUUID?.();
  const scheduledAt = nextHourIn(timezone);
  if (!id) {
    isEditable.value = true;
    return {
      inboxIds,
      files: [],
      imageFormat: 'whole',
      mentions: '',
      isScheduled: false,
      scheduledAt,
    };
  }
  const { data } = await SocialPublicationsAPI.show(id);
  const story = data.payload;
  const isAhead =
    story.status === 'scheduled' && story.scheduled_at > Date.now() / 1000;
  isEditable.value = story.editable;
  return {
    inboxIds: story.targets.map(({ inbox_id: inboxId }) => inboxId),
    files: story.files,
    imageFormat: story.image_format,
    mentions: mentionsText(story.mentions),
    isScheduled: isAhead,
    scheduledAt: isAhead ? clockIn(story.scheduled_at, timezone) : scheduledAt,
  };
};
// how: 'draft', 'schedule' or 'now'.
const write = (id, contents, how) => {
  const params = {
    inbox_ids: contents.inboxIds,
    file_ids: contents.files.map(file => file.id),
    image_format: contents.imageFormat,
    mentions: namesIn(contents.mentions),
    send: how,
    scheduled_at: how === 'schedule' ? contents.scheduledAt : undefined,
  };
  return id
    ? SocialPublicationsAPI.update(id, params)
    : SocialPublicationsAPI.create({
        ...params,
        kind: 'story',
        request_id: requestId,
      });
};

const {
  connections,
  timezone,
  form,
  chosen,
  isBlocked,
  usesInstagram,
  isDirty,
  isLoading,
  loadError,
  isSaving,
  saveError,
  load,
  reloadConnections,
  save,
} = useStoryEditor({
  read,
  write,
  loadErrorText: t('SOCIAL_STORIES.COMPOSE.LOAD_ERROR'),
});

const backTo = view =>
  accountScopedRoute(SOCIAL_ROUTES.STORIES, {}, view ? { view } : {});
const file = computed(() => form.value.files[0]);
const cannotSend = computed(
  () =>
    !chosen.value.length ||
    !file.value ||
    isBlocked.value ||
    isUploading.value ||
    isSaving.value
);
const networks = computed(() =>
  chosen.value
    .map(({ name, username }) => (username ? `${name} (@${username})` : name))
    .join(', ')
);

const DONE = {
  draft: { view: 'draft', text: 'SOCIAL_STORIES.COMPOSE.DRAFT_SAVED' },
  schedule: { view: 'scheduled', text: 'SOCIAL_STORIES.COMPOSE.SCHEDULED' },
  // While it goes out it is among the scheduled ones.
  now: { view: 'scheduled', text: 'SOCIAL_STORIES.ON_ITS_WAY' },
};
const send = async how => {
  const response = await save(how);
  publishDialog.value.close();
  if (!response) return;
  // An earlier "publish now" whose answer was lost: that is the one going out.
  const isTooLate = how !== 'now' && !response.data.payload.editable;
  useAlert(
    isTooLate
      ? t('SOCIAL_STORIES.COMPOSE.ALREADY_SENT')
      : // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
        t(DONE[how].text)
  );
  router.push(backTo(isTooLate ? 'scheduled' : DONE[how].view));
};

watch(
  () => [route.name, route.params.accountId, route.params.publicationId],
  async ([name, , id]) => {
    if (![SOCIAL_ROUTES.NEW_STORY, SOCIAL_ROUTES.EDIT_STORY].includes(name))
      return;
    await load(id);
    if (isEditable.value) return;
    useAlert(t('SOCIAL_STORIES.COMPOSE.ALREADY_SENT'));
    router.replace(backTo());
  },
  { immediate: true }
);
</script>

<template>
  <CrmPageLayout
    :title="
      route.params.publicationId
        ? t('SOCIAL_STORIES.COMPOSE.EDIT_TITLE')
        : t('SOCIAL_STORIES.COMPOSE.TITLE')
    "
    :description="t('SOCIAL_STORIES.COMPOSE.DESCRIPTION')"
    :back-url="backTo()"
    :back-label="t('SOCIAL_STORIES.TITLE')"
    stable-scrollbar
  >
    <ListingState
      v-if="isLoading || loadError"
      :is-loading="isLoading"
      :error="loadError"
      @retry="load(route.params.publicationId)"
    />
    <div
      v-else
      class="grid items-start gap-8 lg:grid-cols-[minmax(0,1fr)_20rem]"
    >
      <form
        class="flex flex-col min-w-0 gap-6"
        @submit.prevent="
          form.isScheduled ? send('schedule') : publishDialog.open()
        "
      >
        <NetworkChoice
          v-model="form.inboxIds"
          :label="t('SOCIAL_STORIES.NETWORKS')"
          :connections="connections"
          @reconnected="reloadConnections"
        />
        <MediaPicker
          v-model="form.files"
          v-model:uploading="isUploading"
          :max="1"
        />
        <StoryLook
          v-model:image-format="form.imageFormat"
          v-model:mentions="form.mentions"
          :has-photos="file?.kind === 'image'"
          :uses-instagram="usesInstagram"
        />
        <WhenChoice
          v-model:is-scheduled="form.isScheduled"
          v-model:scheduled-at="form.scheduledAt"
          :timezone="timezone"
        />

        <p
          v-if="saveError"
          role="alert"
          class="p-3 mb-0 text-sm break-words rounded-xl bg-n-ruby-2 text-n-ruby-11"
        >
          {{ saveError }}
        </p>
        <div class="flex flex-wrap gap-3">
          <Button
            type="submit"
            :icon="
              form.isScheduled ? 'i-lucide-calendar-check' : 'i-lucide-send'
            "
            :label="
              form.isScheduled
                ? t('SOCIAL_MEDIA.COMPOSE.SCHEDULE')
                : t('SOCIAL_MEDIA.PUBLICATION.PUBLISH.ACTION')
            "
            :disabled="cannotSend"
            data-testid="send"
          />
          <Button
            type="button"
            variant="faded"
            color="slate"
            :label="t('SOCIAL_MEDIA.COMPOSE.SAVE_DRAFT')"
            :disabled="isUploading || isSaving"
            data-testid="save-draft"
            @click="send('draft')"
          />
        </div>
      </form>

      <StoryPreview
        class="lg:sticky lg:top-0"
        :file="file"
        :image-format="form.imageFormat"
        :empty-text="t('SOCIAL_STORIES.PREVIEW.EMPTY')"
      />
    </div>

    <Dialog
      ref="publishDialog"
      width="md"
      :title="t('SOCIAL_STORIES.COMPOSE.PUBLISH_TITLE')"
      :description="t('SOCIAL_MEDIA.PUBLICATION.PUBLISH.HINT', { networks })"
      :confirm-button-label="t('SOCIAL_MEDIA.PUBLICATION.PUBLISH.CONFIRM')"
      :is-loading="isSaving"
      @confirm="send('now')"
    />
    <LeaveGuard
      :is-dirty="isDirty || isUploading"
      :hint="t('SOCIAL_STORIES.LEAVE_HINT')"
    />
  </CrmPageLayout>
</template>
