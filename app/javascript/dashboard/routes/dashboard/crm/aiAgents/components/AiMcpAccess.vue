<script setup>
import { computed, onMounted, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import CrmAiMcpAccessesAPI from 'dashboard/api/crmAiMcpAccesses';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import AiMcpConnect from './AiMcpConnect.vue';
import AiMcpPermissions from './AiMcpPermissions.vue';
import {
  MCP_DEFAULT_PERMISSIONS,
  MCP_SECTION_ID,
  apiErrorMessage,
  formatDate,
} from '../helpers';

// "Configure with an external AI": the accesses an administrator gives to
// Claude, Codex or another AI to read and improve the agents of the account.
// Bots that answer customers by MCP are another thing, in Settings > Bots.
const { t, locale } = useI18n();

const accesses = ref([]);
const meta = ref({ max_name: 60, max_accesses: 10 });
const isLoading = ref(true);
const hasError = ref(false);
const isCreating = ref(false);
const form = reactive({ name: '', permissions: {} });
const errorMessage = ref('');
// Name of the action in progress: 'create' or the id of an access.
const busy = ref(null);
const openId = ref(null);
const revokingId = ref(null);
// The access that was just created, with its key. Gone when it is closed.
const created = ref(null);
const sectionRef = ref(null);

const isFull = computed(() => accesses.value.length >= meta.value.max_accesses);

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmAiMcpAccessesAPI.get();
    accesses.value = data.payload || [];
    meta.value = { ...meta.value, ...(data.meta || {}) };
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const openForm = () => {
  form.name = '';
  form.permissions = { ...MCP_DEFAULT_PERMISSIONS };
  errorMessage.value = '';
  isCreating.value = true;
};

const create = async () => {
  busy.value = 'create';
  errorMessage.value = '';
  try {
    const { data } = await CrmAiMcpAccessesAPI.create({
      name: form.name.trim(),
      ...form.permissions,
    });
    const { token, ...access } = data.payload;
    accesses.value = [...accesses.value, access];
    created.value = { name: access.name, token };
    isCreating.value = false;
  } catch (error) {
    errorMessage.value = apiErrorMessage(
      error,
      t('CRM_AI_AGENTS.GENERIC_ERROR')
    );
  } finally {
    busy.value = null;
  }
};

const runOn = async (access, action) => {
  busy.value = access.id;
  try {
    await action();
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_AI_AGENTS.GENERIC_ERROR')));
  } finally {
    busy.value = null;
  }
};

const changePermission = (access, name, value) =>
  runOn(access, async () => {
    const { data } = await CrmAiMcpAccessesAPI.update(access.id, {
      [name]: value,
    });
    accesses.value = accesses.value.map(item =>
      item.id === access.id ? data.payload : item
    );
    useAlert(t('CRM_AI_AGENTS.MCP.PERMISSIONS.SAVED'));
  });

const revoke = access =>
  runOn(access, async () => {
    await CrmAiMcpAccessesAPI.delete(access.id);
    accesses.value = accesses.value.filter(item => item.id !== access.id);
    revokingId.value = null;
    useAlert(t('CRM_AI_AGENTS.MCP.REVOKED', { name: access.name }));
  });

const copyKey = async () => {
  await copyTextToClipboard(created.value.token);
  useAlert(t('CRM_AI_AGENTS.MCP.CONNECT.COPIED'));
};

const createdText = access =>
  access.created_by
    ? t('CRM_AI_AGENTS.MCP.CREATED_BY', {
        name: access.created_by,
        date: formatDate(access.created_at, locale.value),
      })
    : t('CRM_AI_AGENTS.MCP.CREATED_AT', {
        date: formatDate(access.created_at, locale.value),
      });

const usedText = access =>
  access.last_used_at
    ? t('CRM_AI_AGENTS.MCP.LAST_USED', {
        date: formatDate(access.last_used_at, locale.value),
      })
    : t('CRM_AI_AGENTS.MCP.NEVER_USED');

onMounted(() => {
  load();
  // Coming from the link of the bots page.
  if (window.location.hash === `#${MCP_SECTION_ID}`) {
    sectionRef.value.scrollIntoView?.();
  }
});
</script>

<template>
  <section
    :id="MCP_SECTION_ID"
    ref="sectionRef"
    data-testid="ai-mcp-access"
    class="flex flex-col min-w-0 gap-4 px-4 py-4 mt-4 border rounded-xl border-n-weak"
  >
    <div class="flex flex-wrap items-start justify-between gap-3">
      <div class="flex flex-col flex-1 min-w-0 gap-1 basis-60">
        <h3 class="mb-0 text-base font-medium break-words text-n-slate-12">
          {{ t('CRM_AI_AGENTS.MCP.TITLE') }}
        </h3>
        <p class="mb-0 text-sm break-words text-n-slate-11">
          {{ t('CRM_AI_AGENTS.MCP.DESCRIPTION') }}
        </p>
      </div>
      <Button
        v-if="!isLoading && !hasError && !isCreating && !created"
        data-testid="ai-mcp-new"
        :label="t('CRM_AI_AGENTS.MCP.NEW')"
        icon="i-lucide-plus"
        variant="faded"
        size="sm"
        type="button"
        :disabled="isFull"
        @click="openForm"
      />
    </div>

    <div
      v-if="created"
      data-testid="ai-mcp-created"
      class="flex flex-col min-w-0 gap-4 p-4 rounded-xl bg-n-alpha-1"
    >
      <div class="flex flex-col min-w-0 gap-2">
        <h4 class="mb-0 text-sm font-medium break-words text-n-slate-12">
          {{ t('CRM_AI_AGENTS.MCP.KEY_TITLE', { name: created.name }) }}
        </h4>
        <p
          class="px-3 py-2 mb-0 text-sm break-words rounded-lg bg-n-amber-3 text-n-amber-12"
        >
          {{ t('CRM_AI_AGENTS.MCP.KEY_ONCE') }}
        </p>
        <code
          data-testid="ai-mcp-key"
          class="p-3 text-xs break-all rounded-lg bg-n-alpha-2 text-n-slate-12"
        >
          {{ created.token }}
        </code>
        <div class="flex flex-wrap gap-2">
          <Button
            data-testid="ai-mcp-copy-key"
            :label="t('CRM_AI_AGENTS.MCP.COPY_KEY')"
            icon="i-lucide-copy"
            size="sm"
            type="button"
            @click="copyKey"
          />
          <Button
            data-testid="ai-mcp-key-saved"
            :label="t('CRM_AI_AGENTS.MCP.KEY_SAVED')"
            variant="faded"
            color="slate"
            size="sm"
            type="button"
            @click="created = null"
          />
        </div>
      </div>
      <AiMcpConnect :token="created.token" />
    </div>

    <form
      v-if="isCreating"
      data-testid="ai-mcp-form"
      class="flex flex-col min-w-0 gap-4 p-4 rounded-xl bg-n-alpha-1"
      @submit.prevent="create"
    >
      <Input
        v-model="form.name"
        data-testid="ai-mcp-name"
        :label="t('CRM_AI_AGENTS.MCP.NAME')"
        :placeholder="t('CRM_AI_AGENTS.MCP.NAME_PLACEHOLDER')"
        :maxlength="meta.max_name"
        autofocus
      />
      <AiMcpPermissions
        :permissions="form.permissions"
        @change="(name, value) => (form.permissions[name] = value)"
      />
      <p
        v-if="errorMessage"
        role="alert"
        data-testid="ai-mcp-error"
        class="mb-0 text-sm break-words text-n-ruby-11"
      >
        {{ errorMessage }}
      </p>
      <div class="flex flex-wrap gap-2">
        <Button
          data-testid="ai-mcp-create"
          :label="t('CRM_AI_AGENTS.MCP.CREATE')"
          size="sm"
          type="submit"
          :is-loading="busy === 'create'"
          :disabled="!form.name.trim() || Boolean(busy)"
        />
        <Button
          :label="t('CRM_AI_AGENTS.CANCEL')"
          variant="faded"
          color="slate"
          size="sm"
          type="button"
          @click="isCreating = false"
        />
      </div>
    </form>

    <div v-if="isLoading" class="flex justify-center py-4">
      <Spinner />
    </div>
    <div v-else-if="hasError" class="flex flex-wrap items-center gap-3">
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_AI_AGENTS.MCP.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_AI_AGENTS.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load"
      />
    </div>
    <p
      v-else-if="!accesses.length"
      data-testid="ai-mcp-empty"
      class="mb-0 text-sm text-n-slate-11"
    >
      {{ t('CRM_AI_AGENTS.MCP.EMPTY') }}
    </p>
    <ul
      v-else
      class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
    >
      <li
        v-for="access in accesses"
        :key="access.id"
        data-testid="ai-mcp-row"
        class="flex flex-col gap-2 px-4 py-3"
      >
        <div class="flex flex-wrap items-center gap-x-2 gap-y-1">
          <span class="min-w-0 text-sm font-medium break-words text-n-slate-12">
            {{ access.name }}
          </span>
          <span class="text-xs text-n-slate-11">
            {{ t('CRM_AI_AGENTS.MCP.KEY_END', { hint: access.token_hint }) }}
          </span>
        </div>
        <span class="text-xs break-words text-n-slate-11">
          {{ createdText(access) }}
        </span>
        <span
          data-testid="ai-mcp-last-used"
          class="text-xs break-words text-n-slate-11"
        >
          {{ usedText(access) }}
        </span>
        <p
          v-if="!access.working"
          data-testid="ai-mcp-not-working"
          class="mb-0 text-sm break-words text-n-ruby-11"
        >
          {{ t('CRM_AI_AGENTS.MCP.NOT_WORKING') }}
        </p>
        <AiMcpPermissions
          v-if="openId === access.id"
          class="py-2"
          :permissions="access"
          :disabled="busy === access.id"
          @change="(name, value) => changePermission(access, name, value)"
        />
        <div
          v-if="revokingId === access.id"
          class="flex flex-wrap items-center gap-2"
        >
          <span class="text-sm break-words text-n-ruby-11">
            {{ t('CRM_AI_AGENTS.MCP.CONFIRM_REVOKE') }}
          </span>
          <Button
            data-testid="ai-mcp-confirm-revoke"
            :label="t('CRM_AI_AGENTS.MCP.REVOKE')"
            color="ruby"
            size="sm"
            type="button"
            :is-loading="busy === access.id"
            @click="revoke(access)"
          />
          <Button
            :label="t('CRM_AI_AGENTS.CANCEL')"
            variant="faded"
            color="slate"
            size="sm"
            type="button"
            @click="revokingId = null"
          />
        </div>
        <div v-else class="flex flex-wrap gap-2">
          <Button
            data-testid="ai-mcp-permissions"
            :label="
              openId === access.id
                ? t('CRM_AI_AGENTS.MCP.PERMISSIONS.HIDE')
                : t('CRM_AI_AGENTS.MCP.PERMISSIONS.SHOW')
            "
            :aria-expanded="openId === access.id"
            variant="faded"
            color="slate"
            size="sm"
            type="button"
            @click="openId = openId === access.id ? null : access.id"
          />
          <Button
            data-testid="ai-mcp-revoke"
            :label="t('CRM_AI_AGENTS.MCP.REVOKE')"
            variant="ghost"
            color="ruby"
            size="sm"
            type="button"
            @click="revokingId = access.id"
          />
        </div>
      </li>
    </ul>
    <p v-if="isFull" class="mb-0 text-xs text-n-slate-11">
      {{ t('CRM_AI_AGENTS.MCP.FULL', { max: meta.max_accesses }) }}
    </p>

    <details v-if="!created" data-testid="ai-mcp-guide" class="min-w-0">
      <summary class="text-sm font-medium cursor-pointer text-n-slate-12">
        {{ t('CRM_AI_AGENTS.MCP.CONNECT.TITLE') }}
      </summary>
      <AiMcpConnect class="mt-3" />
    </details>
  </section>
</template>
