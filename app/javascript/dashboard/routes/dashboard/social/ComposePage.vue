<script setup>
// "Nova publicação", and the change of one that is not out yet.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useNumberFormatter } from 'shared/composables/useNumberFormatter';

import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import CrmPageLayout from '../crm/components/CrmPageLayout.vue';
import LeaveGuard from './components/LeaveGuard.vue';
import MediaPicker from './components/MediaPicker.vue';
import NetworkChoice from './components/NetworkChoice.vue';
import PostPreview from './components/PostPreview.vue';
import WhenChoice from './components/WhenChoice.vue';
import { SOCIAL_ROUTES } from './social.routes';
import { usePostForm } from './usePostForm';

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();
const { formatFullNumber } = useNumberFormatter();
const {
  connections,
  timezone,
  form,
  chosen,
  allowsLink,
  captionLimit,
  isBlocked,
  isEditable,
  isDirty,
  isLoading,
  loadError,
  isSaving,
  saveError,
  load,
  reloadConnections,
  save,
} = usePostForm();

const isUploading = ref(false);
const publishDialog = ref(null);

const isEditing = computed(() => route.name === SOCIAL_ROUTES.EDIT_POST);
const backTo = view =>
  accountScopedRoute(SOCIAL_ROUTES.POSTS, {}, view ? { view } : {});

const hasFacebook = computed(() =>
  connections.value.some(({ network }) => network === 'facebook')
);
const hasPhotos = computed(() =>
  form.value.files.some(({ kind }) => kind === 'image')
);
const cannotSend = computed(
  () => !chosen.value.length || isBlocked.value || isUploading.value
);
const networks = computed(() =>
  chosen.value
    .map(({ name, username }) => (username ? `${name} (@${username})` : name))
    .join(', ')
);

const FORMATS = ['original', 'square', 'portrait'];
const formats = computed(() =>
  FORMATS.map(value => ({
    value,
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    label: t(`SOCIAL_MEDIA.COMPOSE.FORMAT.${value.toUpperCase()}`),
  }))
);
const DONE = {
  draft: { view: 'draft', text: 'SOCIAL_MEDIA.COMPOSE.DONE.DRAFT' },
  schedule: { view: 'scheduled', text: 'SOCIAL_MEDIA.COMPOSE.DONE.SCHEDULE' },
  now: { view: '', text: 'SOCIAL_MEDIA.PUBLICATION.ON_ITS_WAY' },
};
const send = async how => {
  const publication = await save(how);
  publishDialog.value.close();
  if (!publication) return;
  // An earlier "publish now" whose answer was lost: that is the one going out.
  const isTooLate = how !== 'now' && !publication.editable;
  useAlert(
    isTooLate
      ? t('SOCIAL_MEDIA.COMPOSE.ALREADY_SENT')
      : // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
        t(DONE[how].text)
  );
  router.push(backTo(isTooLate ? 'scheduled' : DONE[how].view));
};

watch(
  () => [route.name, route.params.accountId, route.params.publicationId],
  async ([name, , id]) => {
    if (![SOCIAL_ROUTES.NEW_POST, SOCIAL_ROUTES.EDIT_POST].includes(name))
      return;
    await load(id);
    if (isEditable.value) return;
    useAlert(t('SOCIAL_MEDIA.COMPOSE.ALREADY_SENT'));
    router.replace(backTo());
  },
  { immediate: true }
);
</script>

<template>
  <CrmPageLayout
    :title="
      isEditing
        ? t('SOCIAL_MEDIA.COMPOSE.EDIT_TITLE')
        : t('SOCIAL_MEDIA.COMPOSE.TITLE')
    "
    :description="t('SOCIAL_MEDIA.COMPOSE.DESCRIPTION')"
    :back-url="backTo()"
    :back-label="t('SOCIAL_MEDIA.POSTS.TITLE')"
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
          :label="t('SOCIAL_MEDIA.COMPOSE.NETWORKS')"
          :connections="connections"
          @reconnected="reloadConnections"
        />

        <MediaPicker v-model="form.files" v-model:uploading="isUploading" />
        <div v-if="hasPhotos" class="flex flex-col gap-2">
          <label
            for="social-image-format"
            class="mb-0 text-sm font-medium text-n-slate-12"
          >
            {{ t('SOCIAL_MEDIA.COMPOSE.FORMAT.LABEL') }}
          </label>
          <Select
            id="social-image-format"
            v-model="form.imageFormat"
            :options="formats"
            class="max-w-full [&>select]:max-w-full"
          />
          <p class="mb-0 text-xs text-n-slate-11">
            {{ t('SOCIAL_MEDIA.COMPOSE.FORMAT.HINT') }}
          </p>
        </div>

        <div class="flex flex-col gap-1">
          <TextArea
            id="social-caption"
            v-model="form.caption"
            :label="t('SOCIAL_MEDIA.COMPOSE.CAPTION.LABEL')"
            :placeholder="t('SOCIAL_MEDIA.COMPOSE.CAPTION.PLACEHOLDER')"
            :message-type="
              form.caption.length > captionLimit ? 'error' : 'info'
            "
            auto-height
            min-height="8rem"
            max-height="24rem"
          />
          <p
            class="mb-0 text-xs text-end tabular-nums"
            :class="
              form.caption.length > captionLimit
                ? 'text-n-ruby-11'
                : 'text-n-slate-11'
            "
          >
            {{
              t('SOCIAL_MEDIA.COMPOSE.CAPTION.COUNT', {
                count: formatFullNumber(form.caption.length),
                limit: formatFullNumber(captionLimit),
              })
            }}
          </p>
        </div>

        <div v-if="hasFacebook" class="flex flex-col gap-1">
          <Input
            v-model="form.link"
            type="url"
            :label="t('SOCIAL_MEDIA.COMPOSE.LINK.LABEL')"
            :placeholder="t('SOCIAL_MEDIA.COMPOSE.LINK.PLACEHOLDER')"
            :disabled="!allowsLink"
          />
          <p class="mb-0 text-xs text-n-slate-11">
            {{ t('SOCIAL_MEDIA.COMPOSE.LINK.HINT') }}
          </p>
        </div>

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
            :disabled="cannotSend || isSaving"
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

      <PostPreview
        class="lg:sticky lg:top-0"
        :connections="chosen"
        :files="form.files"
        :caption="form.caption"
        :link="allowsLink ? form.link : ''"
        :image-format="form.imageFormat"
      />
    </div>

    <Dialog
      ref="publishDialog"
      width="md"
      :title="t('SOCIAL_MEDIA.PUBLICATION.PUBLISH.TITLE')"
      :description="t('SOCIAL_MEDIA.PUBLICATION.PUBLISH.HINT', { networks })"
      :confirm-button-label="t('SOCIAL_MEDIA.PUBLICATION.PUBLISH.CONFIRM')"
      :is-loading="isSaving"
      @confirm="send('now')"
    />
    <LeaveGuard
      :is-dirty="isDirty || isUploading"
      :hint="t('SOCIAL_MEDIA.COMPOSE.LEAVE.HINT')"
    />
  </CrmPageLayout>
</template>
