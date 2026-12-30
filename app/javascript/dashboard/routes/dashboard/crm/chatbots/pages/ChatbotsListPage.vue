<script setup>
import { onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmChatbotsAPI from 'dashboard/api/crmChatbots';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import ScreenTabs from 'dashboard/components-next/screenTabs/ScreenTabs.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import { formatDateTime } from '../../funnels/helpers/time';
import { apiErrorMessage } from '../../funnels/composables/useFunnelBoard';
import { LIMITS, ROUTES } from '../helpers/constants';
import {
  TEMPLATE_IDS,
  templateDescription,
  templateFlow,
  templateName,
} from '../helpers/templates';

// Chatbots of the account (administrators): published or draft, inboxes and
// conversations in progress. A new chatbot opens in the editor.
const { t, locale } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const chatbots = ref([]);
const isLoading = ref(true);
const hasError = ref(false);
const busyIds = ref([]);
const pending = ref(null);
const newName = ref('');
// '' starts blank; otherwise one of TEMPLATE_IDS.
const newTemplate = ref('');
const createError = ref('');
const isCreating = ref(false);
const isDeleting = ref(false);
const createDialog = ref(null);
const deleteDialog = ref(null);

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmChatbotsAPI.get();
    chatbots.value = data.payload || [];
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const openEditor = chatbot =>
  router.push(accountScopedRoute(ROUTES.EDITOR, { chatbotId: chatbot.id }));

const startOptions = [
  {
    id: '',
    name: t('CRM_CHATBOTS.TEMPLATES.BLANK.TITLE'),
    description: t('CRM_CHATBOTS.TEMPLATES.BLANK.DESCRIPTION'),
  },
  ...TEMPLATE_IDS.map(id => ({
    id,
    name: templateName(id, t),
    description: templateDescription(id, t),
  })),
];

// The name follows the template until the person types their own.
const pickTemplate = id => {
  const previous = startOptions.find(item => item.id === newTemplate.value);
  if (
    !newName.value.trim() ||
    (newTemplate.value && newName.value === previous.name)
  ) {
    newName.value = id ? templateName(id, t) : '';
  }
  newTemplate.value = id;
};

const askCreate = () => {
  newName.value = '';
  newTemplate.value = '';
  createError.value = '';
  createDialog.value?.open();
};

const create = async () => {
  const name = newName.value.trim();
  if (!name) {
    createError.value = t('CRM_CHATBOTS.LIST.NAME_REQUIRED');
    return;
  }
  isCreating.value = true;
  createError.value = '';
  try {
    const flow = newTemplate.value ? templateFlow(newTemplate.value, t) : null;
    const { data } = await CrmChatbotsAPI.create(
      flow ? { name, flow } : { name }
    );
    createDialog.value?.close();
    openEditor(data.payload);
  } catch (error) {
    createError.value = apiErrorMessage(error, t('CRM_CHATBOTS.ERROR'));
  } finally {
    isCreating.value = false;
  }
};

const duplicate = async chatbot => {
  busyIds.value = [...busyIds.value, chatbot.id];
  try {
    const { data } = await CrmChatbotsAPI.duplicate(chatbot.id);
    useAlert(t('CRM_CHATBOTS.LIST.DUPLICATED'));
    openEditor(data.payload);
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_CHATBOTS.ERROR')));
  } finally {
    busyIds.value = busyIds.value.filter(id => id !== chatbot.id);
  }
};

const askDelete = chatbot => {
  pending.value = chatbot;
  deleteDialog.value?.open();
};

const confirmDelete = async () => {
  const chatbot = pending.value;
  if (!chatbot) return;
  isDeleting.value = true;
  try {
    await CrmChatbotsAPI.delete(chatbot.id);
    chatbots.value = chatbots.value.filter(item => item.id !== chatbot.id);
    deleteDialog.value?.close();
    useAlert(t('CRM_CHATBOTS.LIST.DELETED'));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_CHATBOTS.ERROR')));
  } finally {
    isDeleting.value = false;
  }
};

const status = chatbot => {
  if (!chatbot.published) return t('CRM_CHATBOTS.STATUS.DRAFT');
  return t('CRM_CHATBOTS.STATUS.PUBLISHED', {
    number: chatbot.published.number,
  });
};

onMounted(load);
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_CHATBOTS.LIST.TITLE')"
    :description="t('CRM_CHATBOTS.LIST.DESCRIPTION')"
  >
    <template #tabs>
      <ScreenTabs group="agents" />
    </template>
    <template #actions>
      <Button
        :label="t('CRM_CHATBOTS.LIST.CREATE')"
        icon="i-lucide-plus"
        size="sm"
        type="button"
        data-test="create-chatbot"
        @click="askCreate"
      />
    </template>

    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_CHATBOTS.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_CHATBOTS.RETRY')"
        size="sm"
        color="slate"
        variant="faded"
        type="button"
        @click="load"
      />
    </div>
    <p
      v-else-if="!chatbots.length"
      class="py-10 mb-0 text-sm text-center text-n-slate-11"
      data-test="empty"
    >
      {{ t('CRM_CHATBOTS.LIST.EMPTY') }}
    </p>
    <ul
      v-else
      class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
    >
      <li
        v-for="chatbot in chatbots"
        :key="chatbot.id"
        class="flex flex-col gap-3 px-4 py-3 sm:flex-row sm:items-center"
        data-test="chatbot-row"
      >
        <RouterLink
          :to="accountScopedRoute(ROUTES.EDITOR, { chatbotId: chatbot.id })"
          class="flex flex-col flex-1 min-w-0 gap-1 rounded-md group"
        >
          <span
            class="text-sm font-medium break-words text-n-slate-12 group-hover:underline"
          >
            {{ chatbot.name }}
          </span>
          <span
            v-if="chatbot.description"
            class="text-sm break-words text-n-slate-11"
          >
            {{ chatbot.description }}
          </span>
          <span
            class="flex flex-wrap items-center text-xs gap-x-3 gap-y-1 text-n-slate-11"
          >
            <span
              :class="chatbot.published ? 'text-n-teal-11' : ''"
              data-test="chatbot-status"
            >
              {{ status(chatbot) }}
            </span>
            <span
              v-if="chatbot.published && chatbot.has_draft"
              class="text-n-amber-11"
            >
              {{ t('CRM_CHATBOTS.STATUS.UNPUBLISHED_CHANGES') }}
            </span>
            <span>
              {{
                t(
                  'CRM_CHATBOTS.LIST.INBOXES',
                  { count: chatbot.inboxes.length },
                  chatbot.inboxes.length
                )
              }}
            </span>
            <span
              :class="{ 'text-n-amber-11': chatbot.active_conversations > 0 }"
            >
              {{
                t(
                  'CRM_CHATBOTS.LIST.ACTIVE',
                  { count: chatbot.active_conversations },
                  chatbot.active_conversations
                )
              }}
            </span>
            <span>
              {{
                t('CRM_CHATBOTS.LIST.UPDATED_AT', {
                  time: formatDateTime(locale, chatbot.updated_at),
                })
              }}
            </span>
          </span>
        </RouterLink>
        <div class="flex items-center flex-shrink-0 gap-2">
          <Button
            icon="i-lucide-copy"
            size="sm"
            color="slate"
            variant="ghost"
            type="button"
            :disabled="busyIds.includes(chatbot.id)"
            :aria-label="t('CRM_CHATBOTS.LIST.DUPLICATE')"
            :title="t('CRM_CHATBOTS.LIST.DUPLICATE')"
            data-test="chatbot-duplicate"
            @click="duplicate(chatbot)"
          />
          <Button
            icon="i-lucide-trash-2"
            size="sm"
            color="slate"
            variant="ghost"
            type="button"
            :disabled="busyIds.includes(chatbot.id)"
            :aria-label="t('CRM_CHATBOTS.LIST.DELETE')"
            :title="t('CRM_CHATBOTS.LIST.DELETE')"
            data-test="chatbot-delete"
            @click="askDelete(chatbot)"
          />
        </div>
      </li>
    </ul>

    <Dialog
      ref="createDialog"
      :title="t('CRM_CHATBOTS.LIST.CREATE')"
      :confirm-button-label="t('CRM_CHATBOTS.LIST.CREATE_CONFIRM')"
      :cancel-button-label="t('CRM_CHATBOTS.CANCEL')"
      :is-loading="isCreating"
      @confirm="create"
    >
      <Input
        v-model="newName"
        :label="t('CRM_CHATBOTS.NAME')"
        :placeholder="t('CRM_CHATBOTS.NAME_PLACEHOLDER')"
        :message="createError"
        :message-type="createError ? 'error' : 'info'"
        :maxlength="LIMITS.NAME_MAX"
        autofocus
        data-test="new-name"
        @enter="create"
      />
      <fieldset class="flex flex-col gap-2 p-0 m-0 mt-4 border-0">
        <legend class="p-0 mb-2 text-sm font-medium text-n-slate-12">
          {{ t('CRM_CHATBOTS.TEMPLATES.START') }}
        </legend>
        <label
          v-for="option in startOptions"
          :key="option.id || 'blank'"
          class="flex items-start gap-3 p-3 border cursor-pointer rounded-xl has-[:focus-visible]:ring-2 has-[:focus-visible]:ring-n-brand"
          :class="
            option.id === newTemplate
              ? 'border-n-brand bg-n-alpha-2'
              : 'border-n-weak'
          "
          data-test="new-template"
        >
          <input
            type="radio"
            name="crm-chatbot-template"
            class="flex-shrink-0 m-0 mt-1"
            :value="option.id"
            :checked="option.id === newTemplate"
            @change="pickTemplate(option.id)"
          />
          <span class="flex flex-col flex-1 min-w-0 gap-1">
            <span class="text-sm font-medium break-words text-n-slate-12">
              {{ option.name }}
            </span>
            <span class="text-sm break-words text-n-slate-11">
              {{ option.description }}
            </span>
          </span>
        </label>
      </fieldset>
    </Dialog>
    <Dialog
      ref="deleteDialog"
      type="alert"
      :title="t('CRM_CHATBOTS.DELETE.TITLE')"
      :description="
        t('CRM_CHATBOTS.DELETE.DESCRIPTION', { name: pending?.name || '' })
      "
      :confirm-button-label="t('CRM_CHATBOTS.DELETE.CONFIRM')"
      :cancel-button-label="t('CRM_CHATBOTS.CANCEL')"
      :is-loading="isDeleting"
      @confirm="confirmDelete"
    />
  </CrmPageLayout>
</template>
