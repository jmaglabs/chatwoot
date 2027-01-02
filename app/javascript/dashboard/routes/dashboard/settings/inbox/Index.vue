<script setup>
import { computed, onActivated, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import Avatar from 'next/avatar/Avatar.vue';
import { useAdmin } from 'dashboard/composables/useAdmin';
import SettingsLayout from '../SettingsLayout.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import {
  useMapGetter,
  useStoreGetters,
  useStore,
} from 'dashboard/composables/store';
import ChannelName from './components/ChannelName.vue';
import GoogleConnectionRow from '../googleBusiness/components/ConnectionRow.vue';
import RemoveGoogleDialog from '../googleBusiness/components/RemoveDialog.vue';
import { useGoogleConnections } from '../googleBusiness/useGoogleConnections';
import { useInstagramAds } from './useInstagramAds';
import { inboxSyncProblem } from '../../webmail/helpers/syncStatus';
import ChannelIcon from 'next/icon/ChannelIcon.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import {
  getInboxIdentifier,
  INBOX_TYPES,
  searchInboxes,
} from 'dashboard/helper/inbox';

const IDENTIFIER_SEPARATOR = '·';

const getters = useStoreGetters();
const store = useStore();
const { t } = useI18n();
const { isAdmin } = useAdmin();

const showDeletePopup = ref(false);
const selectedInbox = ref({});
const searchQuery = ref('');

const inboxes = useMapGetter('inboxes/getInboxes');

const {
  settings: googleSettings,
  connections: googleConnections,
  load: loadGoogle,
} = useGoogleConnections();
const removeGoogleDialog = ref(null);

const { isBlocked: adsBlocked, load: loadAds } = useInstagramAds();

const loadGoogleRows = () => {
  if (isAdmin.value) loadGoogle();
};
// The inboxes may arrive after the page opens.
const hasInstagram = computed(() =>
  (inboxes.value || []).some(
    inbox => inbox.channel_type === INBOX_TYPES.INSTAGRAM
  )
);
const loadAdsNotice = () => {
  if (isAdmin.value && hasInstagram.value) loadAds();
};
watch(hasInstagram, loadAdsNotice, { immediate: true });
onMounted(loadGoogleRows);
onActivated(() => {
  store.dispatch('inboxes/get');
  loadGoogleRows();
  loadAdsNotice();
});

// Not inboxes: each Google Business profile is a row like theirs, and so is a
// login without any profile, to finish it.
const googleRows = computed(() =>
  googleConnections.value.flatMap(connection => {
    const rowOf = profile => ({
      id: `google-${connection.id}-${profile?.id || ''}`,
      name:
        profile?.title ||
        connection.google_account ||
        t('GOOGLE_BUSINESS.TITLE'),
      channel_type: t('GOOGLE_BUSINESS.TITLE'),
      channel_identifier: profile?.address || '',
      google: { connection, profile },
    });
    return connection.profiles.length
      ? connection.profiles.map(rowOf)
      : [rowOf(null)];
  })
);

const inboxesList = computed(() => {
  const rows = (inboxes.value || []).map(inbox => ({
    ...inbox,
    channel_identifier: getInboxIdentifier(inbox),
  }));
  return [...rows, ...googleRows.value].sort((a, b) =>
    a.name.localeCompare(b.name)
  );
});

const filteredInboxesList = computed(() => {
  const query = searchQuery.value.trim();
  if (!query) return inboxesList.value;
  return searchInboxes(inboxesList.value, query);
});

// The login of these networks serves more than the conversations.
const usesOf = inbox => {
  if (!inbox.reads_comments) return '';
  return inbox.channel_type === INBOX_TYPES.FB
    ? t('INBOX_MGMT.SOCIAL_CONNECTION.LIST_FACEBOOK')
    : t('INBOX_MGMT.SOCIAL_CONNECTION.LIST_INSTAGRAM');
};

const uiFlags = computed(() => getters['inboxes/getUIFlags'].value);

const deleteConfirmText = computed(
  () => `${t('INBOX_MGMT.DELETE.CONFIRM.YES')} ${selectedInbox.value.name}`
);

const deleteRejectText = computed(
  () => `${t('INBOX_MGMT.DELETE.CONFIRM.NO')} ${selectedInbox.value.name}`
);

const confirmDeleteMessage = computed(
  () => `${t('INBOX_MGMT.DELETE.CONFIRM.MESSAGE')} ${selectedInbox.value.name}?`
);
const confirmPlaceHolderText = computed(
  () =>
    `${t('INBOX_MGMT.DELETE.CONFIRM.PLACE_HOLDER', {
      inboxName: selectedInbox.value.name,
    })}`
);

const deleteInbox = async ({ id }) => {
  try {
    await store.dispatch('inboxes/delete', id);
    useAlert(t('INBOX_MGMT.DELETE.API.SUCCESS_MESSAGE'));
  } catch (error) {
    useAlert(t('INBOX_MGMT.DELETE.API.ERROR_MESSAGE'));
  }
};
const closeDelete = () => {
  showDeletePopup.value = false;
  selectedInbox.value = {};
};

const confirmDeletion = () => {
  deleteInbox(selectedInbox.value);
  closeDelete();
};
const openDelete = inbox => {
  showDeletePopup.value = true;
  selectedInbox.value = inbox;
};
</script>

<template>
  <SettingsLayout
    :no-records-found="!inboxesList.length"
    :no-records-message="$t('INBOX_MGMT.LIST.404')"
    :is-loading="uiFlags.isFetching"
  >
    <template #header>
      <BaseSettingsHeader
        v-model:search-query="searchQuery"
        :title="$t('INBOX_MGMT.HEADER')"
        :description="$t('INBOX_MGMT.DESCRIPTION')"
        :link-text="$t('INBOX_MGMT.LEARN_MORE')"
        :search-placeholder="$t('INBOX_MGMT.SEARCH_PLACEHOLDER')"
        feature-name="inboxes"
      >
        <template v-if="inboxesList.length && !uiFlags.isFetching" #count>
          <span class="text-body-main text-n-slate-11">
            {{ $t('INBOX_MGMT.COUNT', { n: inboxesList.length }) }}
          </span>
        </template>
        <template #actions>
          <router-link v-if="isAdmin" :to="{ name: 'settings_inbox_new' }">
            <Button :label="$t('SETTINGS.INBOXES.NEW_INBOX')" size="sm" />
          </router-link>
        </template>
      </BaseSettingsHeader>
    </template>
    <template #body>
      <span
        v-if="!filteredInboxesList.length && searchQuery"
        class="flex-1 flex items-center justify-center py-20 text-center text-body-main !text-base text-n-slate-11"
      >
        {{ $t('INBOX_MGMT.NO_RESULTS') }}
      </span>
      <div v-else class="divide-y divide-n-weak border-t border-n-weak">
        <template v-for="inbox in filteredInboxesList" :key="inbox.id">
          <GoogleConnectionRow
            v-if="inbox.google"
            :name="inbox.name"
            v-bind="inbox.google"
            @remove="removeGoogleDialog?.open(inbox.google)"
          />
          <div
            v-else
            class="flex justify-between flex-row items-start gap-4 py-4"
          >
            <div class="flex items-center gap-4 min-w-0 flex-1">
              <div
                v-if="inbox.avatar_url"
                class="bg-n-alpha-3 rounded-xl size-10 ring ring-n-solid-1 border border-n-strong shadow-sm grid place-items-center"
              >
                <Avatar
                  :src="inbox.avatar_url"
                  :name="inbox.name"
                  :size="24"
                  rounded-full
                />
              </div>
              <div
                v-else
                class="size-10 shrink-0 justify-center bg-n-alpha-3 rounded-xl ring ring-n-solid-1 border border-n-strong shadow-sm grid place-items-center"
              >
                <ChannelIcon class="size-6 text-n-slate-10" :inbox="inbox" />
              </div>
              <div class="flex flex-col items-start gap-1 min-w-0">
                <span
                  :title="inbox.name"
                  class="block text-heading-3 text-n-slate-12 capitalize truncate max-w-full"
                >
                  {{ inbox.name }}
                </span>
                <div
                  class="flex items-center gap-1 min-w-0 max-w-full text-body-main text-n-slate-11"
                >
                  <ChannelName
                    :channel-type="inbox.channel_type"
                    :medium="inbox.medium"
                    class="shrink-0"
                  />
                  <template v-if="inbox.channel_identifier">
                    <span aria-hidden="true">{{ IDENTIFIER_SEPARATOR }}</span>
                    <bdi
                      dir="auto"
                      :title="inbox.channel_identifier"
                      class="truncate"
                      data-test-id="channel-identifier"
                    >
                      {{ inbox.channel_identifier }}
                    </bdi>
                  </template>
                </div>
                <span
                  v-if="usesOf(inbox)"
                  class="text-sm break-words text-n-slate-11"
                  data-test-id="social-uses"
                >
                  {{ usesOf(inbox) }}
                </span>
                <router-link
                  v-if="adsBlocked(inbox)"
                  :to="{
                    name: 'settings_inbox_show',
                    params: { inboxId: inbox.id },
                  }"
                  class="break-words text-label-small text-n-amber-12 hover:underline"
                  data-test-id="ads-blocked"
                >
                  {{ $t('INBOX_MGMT.SOCIAL_CONNECTION.LIST_ADS_BLOCKED') }}
                </router-link>
                <router-link
                  v-if="inboxSyncProblem(inbox)"
                  :to="{
                    name: 'settings_inbox_show',
                    params: { inboxId: inbox.id },
                  }"
                  class="break-words text-label-small text-n-amber-12 hover:underline"
                  data-test-id="email-sync-failing"
                >
                  {{ $t('INBOX_MGMT.EMAIL_SYNC.LIST_FAILING') }}
                </router-link>
              </div>
            </div>
            <div class="flex gap-3 justify-end shrink-0">
              <router-link
                :to="{
                  name: 'inbox_dashboard',
                  params: { inbox_id: inbox.id },
                }"
              >
                <Button
                  v-tooltip.top="$t('INBOX_MGMT.VIEW_CONVERSATIONS')"
                  icon="i-woot-messages"
                  slate
                  sm
                />
              </router-link>
              <router-link
                :to="{
                  name: 'settings_inbox_show',
                  params: { inboxId: inbox.id },
                }"
              >
                <Button
                  v-if="isAdmin"
                  v-tooltip.top="$t('INBOX_MGMT.SETTINGS')"
                  icon="i-woot-settings"
                  slate
                  sm
                />
              </router-link>
              <Button
                v-if="isAdmin"
                v-tooltip.top="$t('INBOX_MGMT.DELETE.BUTTON_TEXT')"
                icon="i-woot-bin"
                slate
                sm
                class="hover:enabled:text-n-ruby-11 hover:enabled:bg-n-ruby-2"
                @click="openDelete(inbox)"
              />
            </div>
          </div>
        </template>
      </div>
    </template>

    <RemoveGoogleDialog
      ref="removeGoogleDialog"
      @removed="googleSettings = $event"
    />
    <woot-confirm-delete-modal
      v-if="showDeletePopup"
      v-model:show="showDeletePopup"
      :title="$t('INBOX_MGMT.DELETE.CONFIRM.TITLE')"
      :message="confirmDeleteMessage"
      :confirm-text="deleteConfirmText"
      :reject-text="deleteRejectText"
      :confirm-value="selectedInbox.name"
      :confirm-place-holder-text="confirmPlaceHolderText"
      @on-confirm="confirmDeletion"
      @on-close="closeDelete"
    />
  </SettingsLayout>
</template>
