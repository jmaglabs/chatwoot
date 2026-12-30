<script setup>
// Automations of the comments: turn on and off, see how many
// comments each one answered, open, delete.
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import InstagramCommentAutomationsAPI from 'dashboard/api/instagramCommentAutomations';

import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import ScreenTabs from 'dashboard/components-next/screenTabs/ScreenTabs.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import CrmEmptyState from '../../crm/components/CrmEmptyState.vue';
import CrmPageLayout from '../../crm/components/CrmPageLayout.vue';
import { apiErrorMessage } from '../../crm/funnels/composables/useFunnelBoard';
import { AUTOMATION_ROUTES } from '../instagramComments.routes';

const { t } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const automations = ref([]);
const isPaused = ref(false);
const isLoading = ref(true);
const loadError = ref('');
const busyId = ref(null);
const deleting = ref(null);
const deleteDialog = ref(null);

const load = async () => {
  isLoading.value = true;
  loadError.value = '';
  try {
    const { data } = await InstagramCommentAutomationsAPI.get();
    automations.value = data.payload;
    isPaused.value = data.meta.paused;
  } catch {
    loadError.value = t('INSTAGRAM_COMMENTS.AUTOMATIONS.LOAD_ERROR');
  } finally {
    isLoading.value = false;
  }
};
load();

const showError = error =>
  useAlert(apiErrorMessage(error, t('INSTAGRAM_COMMENTS.ACTIONS.ERROR')));

const turn = async (automation, enabled) => {
  busyId.value = automation.id;
  try {
    await InstagramCommentAutomationsAPI.update(automation.id, { enabled });
    automation.enabled = enabled;
    useAlert(
      enabled
        ? t('INSTAGRAM_COMMENTS.AUTOMATIONS.TURNED_ON')
        : t('INSTAGRAM_COMMENTS.AUTOMATIONS.TURNED_OFF')
    );
  } catch (error) {
    showError(error);
  } finally {
    busyId.value = null;
  }
};

const askDelete = automation => {
  deleting.value = automation;
  deleteDialog.value.open();
};

const confirmDelete = async () => {
  const { id } = deleting.value;
  busyId.value = id;
  try {
    await InstagramCommentAutomationsAPI.delete(id);
    automations.value = automations.value.filter(item => item.id !== id);
    useAlert(t('INSTAGRAM_COMMENTS.AUTOMATIONS.DELETE.SUCCESS'));
  } catch (error) {
    showError(error);
  } finally {
    busyId.value = null;
    deleteDialog.value.close();
  }
};

const scope = ({ all_posts: allPosts, post_ids: postIds }) =>
  allPosts
    ? t('INSTAGRAM_COMMENTS.AUTOMATIONS.SCOPE.ALL')
    : t(
        'INSTAGRAM_COMMENTS.AUTOMATIONS.SCOPE.CHOSEN',
        { count: postIds.length },
        postIds.length
      );
const trigger = ({ match_type: matchType, keywords }) =>
  matchType === 'any'
    ? t('INSTAGRAM_COMMENTS.AUTOMATIONS.MATCH.ANY')
    : t('INSTAGRAM_COMMENTS.AUTOMATIONS.KEYWORDS_SUMMARY', {
        words: keywords.join(', '),
      });
const AI_LABELS = {
  suggest: () => t('INSTAGRAM_COMMENTS.AUTOMATIONS.AI.SUMMARY_SUGGEST'),
  auto: () => t('INSTAGRAM_COMMENTS.AUTOMATIONS.AI.SUMMARY_AUTO'),
};
const linkTo = (name, { id }) => accountScopedRoute(name, { automationId: id });
</script>

<template>
  <CrmPageLayout
    :title="t('INSTAGRAM_COMMENTS.AUTOMATIONS.TITLE')"
    :description="t('INSTAGRAM_COMMENTS.AUTOMATIONS.DESCRIPTION')"
  >
    <template #tabs>
      <ScreenTabs group="comments" />
    </template>
    <template #actions>
      <Button
        :label="t('INSTAGRAM_COMMENTS.AUTOMATIONS.NEW')"
        icon="i-lucide-plus"
        size="sm"
        type="button"
        data-testid="new-automation"
        @click="router.push(accountScopedRoute(AUTOMATION_ROUTES.NEW))"
      />
    </template>

    <ListingState
      v-if="isLoading || loadError"
      :is-loading="isLoading"
      :error="loadError"
      @retry="load"
    />
    <CrmEmptyState
      v-else-if="!automations.length"
      icon="i-lucide-zap"
      :title="t('INSTAGRAM_COMMENTS.AUTOMATIONS.EMPTY.TITLE')"
      :hint="t('INSTAGRAM_COMMENTS.AUTOMATIONS.EMPTY.HINT')"
    />
    <template v-else>
      <p
        v-if="isPaused"
        role="status"
        class="flex items-start gap-2 p-3 mb-0 text-sm rounded-xl bg-n-amber-3 text-n-amber-11"
      >
        <span class="mt-0.5 i-lucide-pause size-4 shrink-0" />
        {{ t('INSTAGRAM_COMMENTS.AUTOMATIONS.PAUSED') }}
      </p>
      <ul
        class="flex flex-col p-0 m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <li
          v-for="automation in automations"
          :key="automation.id"
          class="flex flex-col gap-3 px-4 py-3 sm:flex-row sm:items-center"
          data-testid="automation"
        >
          <div class="flex flex-col flex-1 min-w-0 gap-1">
            <RouterLink
              :to="linkTo(AUTOMATION_ROUTES.EDIT, automation)"
              class="text-sm font-medium break-words text-n-slate-12 hover:underline"
            >
              {{ automation.name }}
            </RouterLink>
            <span class="text-sm break-words text-n-slate-11">
              {{ trigger(automation) }}
            </span>
            <span
              class="flex flex-wrap text-xs gap-x-3 gap-y-1 text-n-slate-11"
            >
              <span>{{ automation.inbox_name }}</span>
              <span>{{ scope(automation) }}</span>
              <span v-if="AI_LABELS[automation.ai_mode]">
                {{ AI_LABELS[automation.ai_mode]() }}
              </span>
              <span>
                {{
                  t(
                    'INSTAGRAM_COMMENTS.AUTOMATIONS.DONE_COUNT',
                    { count: automation.done_count },
                    automation.done_count
                  )
                }}
              </span>
              <span v-if="automation.to_approve_count" class="text-n-amber-11">
                {{
                  t(
                    'INSTAGRAM_COMMENTS.AUTOMATIONS.TO_APPROVE_COUNT',
                    { count: automation.to_approve_count },
                    automation.to_approve_count
                  )
                }}
              </span>
              <span v-if="automation.failed_count" class="text-n-ruby-11">
                {{
                  t(
                    'INSTAGRAM_COMMENTS.AUTOMATIONS.FAILED_COUNT',
                    { count: automation.failed_count },
                    automation.failed_count
                  )
                }}
              </span>
            </span>
          </div>
          <div class="flex items-center gap-2 shrink-0">
            <span class="flex items-center gap-2 text-sm text-n-slate-11 me-2">
              <Switch
                :model-value="automation.enabled"
                :disabled="busyId === automation.id"
                :aria-label="
                  t('INSTAGRAM_COMMENTS.AUTOMATIONS.TURN', {
                    name: automation.name,
                  })
                "
                @update:model-value="turn(automation, $event)"
              />
              {{
                automation.enabled
                  ? t('INSTAGRAM_COMMENTS.AUTOMATIONS.ON')
                  : t('INSTAGRAM_COMMENTS.AUTOMATIONS.OFF')
              }}
            </span>
            <RouterLink
              :to="linkTo(AUTOMATION_ROUTES.HISTORY, automation)"
              class="px-2 text-sm text-n-blue-11 hover:underline"
              data-testid="automation-history"
            >
              {{ t('INSTAGRAM_COMMENTS.AUTOMATIONS.HISTORY.TITLE') }}
            </RouterLink>
            <Button
              icon="i-lucide-trash-2"
              size="sm"
              color="slate"
              variant="ghost"
              type="button"
              :disabled="busyId === automation.id"
              :aria-label="
                t('INSTAGRAM_COMMENTS.AUTOMATIONS.DELETE.LABEL', {
                  name: automation.name,
                })
              "
              data-testid="delete-automation"
              @click="askDelete(automation)"
            />
          </div>
        </li>
      </ul>
    </template>

    <Dialog
      ref="deleteDialog"
      type="alert"
      :title="t('INSTAGRAM_COMMENTS.AUTOMATIONS.DELETE.TITLE')"
      :description="
        t('INSTAGRAM_COMMENTS.AUTOMATIONS.DELETE.DESCRIPTION', {
          name: deleting?.name,
        })
      "
      :confirm-button-label="t('INSTAGRAM_COMMENTS.AUTOMATIONS.DELETE.CONFIRM')"
      :cancel-button-label="t('INSTAGRAM_COMMENTS.ACTIONS.CANCEL')"
      :is-loading="Boolean(deleting) && busyId === deleting.id"
      @confirm="confirmDelete"
    />
  </CrmPageLayout>
</template>
