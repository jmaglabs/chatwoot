<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmAiToolsAPI from 'dashboard/api/crmAiTools';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import AiToolMcpPicker from '../components/AiToolMcpPicker.vue';
import AiToolParameters from '../components/AiToolParameters.vue';
import AiToolTest from '../components/AiToolTest.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import {
  findService,
  formForService,
  pendingMarker,
  serviceText,
} from '../integrationCatalog';
import { ROUTES, apiErrorMessage } from '../helpers';
import {
  AUTH_TYPES,
  KINDS,
  METHODS,
  TOOL_LIMITS,
  buildTool,
  emptyTool,
  formFromTool,
  hasBody,
  toolProblem,
} from '../tools';

// Create one tool of another system, or edit it: an API address (http) or a
// server MCP (mcp), chosen on creation only. The secret is written, never read
// back: a blank field keeps the saved one. Which agents use it is chosen in the
// form of each agent.
const { t } = useI18n();
const route = useRoute();
const vueRouter = useRouter();
const { accountScopedRoute } = useAccount();

const fieldClass =
  'w-full px-3 py-2 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12 focus:outline-none focus:border-n-brand';
// Shown as an example in the texts: vue-i18n would read the braces.
const EXAMPLE = '{{pedido_id}}';
const BODY_EXAMPLE = `{"pedido": "${EXAMPLE}"}`;

const toolId = computed(() => route.params.toolId);
const isEditing = computed(() => Boolean(toolId.value));

const saved = ref(null);
const form = ref(emptyTool());
const savedConfig = ref('');
const encryptionAvailable = ref(true);
const isLoading = ref(true);
const hasError = ref(false);
const errorMessage = ref('');
const isSaving = ref(false);

// ?service= of the catalog: the new tool starts filled for it.
const service = computed(() =>
  isEditing.value ? null : findService(route.query?.service)
);
const newForm = () =>
  service.value ? formForService(t, service.value) : emptyTool();

const config = computed(() => buildTool(form.value));
const hasChanges = computed(
  () => isEditing.value && JSON.stringify(config.value) !== savedConfig.value
);
// The saved secret only counts while the kind of authentication is the same.
const hasSavedSecret = computed(
  () =>
    Boolean(saved.value?.has_secret) &&
    saved.value.auth_type === form.value.auth_type
);
const needsSecret = computed(() => form.value.auth_type !== 'none');
const isMcp = computed(() => form.value.kind === 'mcp');
const usedBy = computed(() =>
  (saved.value?.agents || []).map(agent => agent.name).join(', ')
);

const open = payload => {
  saved.value = payload;
  form.value = formFromTool(payload);
  savedConfig.value = JSON.stringify(config.value);
};

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const [list, tool] = await Promise.all([
      CrmAiToolsAPI.get(),
      isEditing.value ? CrmAiToolsAPI.show(toolId.value) : null,
    ]);
    encryptionAvailable.value = list.data.meta?.encryption_available !== false;
    if (tool) open(tool.data.payload);
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const save = async () => {
  isSaving.value = true;
  errorMessage.value = '';
  try {
    if (isEditing.value) {
      const { data } = await CrmAiToolsAPI.update(toolId.value, config.value);
      open(data.payload);
      useAlert(t('CRM_AI_TOOLS.FORM.SAVED'));
    } else {
      const { data } = await CrmAiToolsAPI.create(config.value);
      useAlert(t('CRM_AI_TOOLS.FORM.CREATED'));
      vueRouter.replace(
        accountScopedRoute(ROUTES.TOOL_EDIT, { toolId: data.payload.id })
      );
    }
  } catch (error) {
    errorMessage.value = apiErrorMessage(
      error,
      t('CRM_AI_AGENTS.GENERIC_ERROR')
    );
  } finally {
    isSaving.value = false;
  }
};

const submit = () => {
  const problem = toolProblem(form.value, {
    hasSavedSecret: hasSavedSecret.value,
  });
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  errorMessage.value = problem ? t(`CRM_AI_TOOLS.FORM.ERRORS.${problem}`) : '';
  const marker = pendingMarker(form.value);
  if (!errorMessage.value && marker) {
    errorMessage.value = t('CRM_AI_CATALOG.CHANGE_MARKER', { marker });
  }
  if (!errorMessage.value) save();
};

watch(
  toolId,
  () => {
    saved.value = null;
    form.value = newForm();
    errorMessage.value = '';
    load();
  },
  { immediate: true }
);
</script>

<template>
  <CrmPageLayout
    :title="
      isEditing
        ? saved?.name || t('CRM_AI_TOOLS.FORM.EDIT_TITLE')
        : t('CRM_AI_TOOLS.FORM.NEW_TITLE')
    "
    :back-url="accountScopedRoute(ROUTES.TOOLS)"
    :back-label="t('CRM_AI_TOOLS.TITLE')"
  >
    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_AI_TOOLS.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_AI_AGENTS.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load"
      />
    </div>
    <template v-else>
      <div
        v-if="service"
        class="flex flex-col min-w-0 gap-1 px-4 py-3 text-sm rounded-xl bg-n-alpha-2"
        data-testid="ai-tool-service"
      >
        <p class="mb-0 font-medium break-words text-n-slate-12">
          {{ t('CRM_AI_CATALOG.CONNECTING', { name: service.name }) }}
        </p>
        <p class="mb-0 break-words text-n-slate-11">
          {{ serviceText(t, service, 'KEY_HELP') }}
        </p>
        <p
          v-if="service.sends"
          class="mb-0 break-words text-n-amber-11"
          data-testid="ai-tool-service-sends"
        >
          {{ t('CRM_AI_CATALOG.SENDS') }}
        </p>
      </div>

      <form
        data-testid="ai-tool-form"
        class="flex flex-col gap-6"
        novalidate
        @submit.prevent="submit"
      >
        <section class="flex flex-col gap-4">
          <h2 class="mb-0 text-sm font-medium text-n-slate-12">
            {{ t('CRM_AI_TOOLS.FORM.ABOUT') }}
          </h2>
          <fieldset
            v-if="!isEditing"
            data-testid="ai-tool-kind"
            class="flex flex-col gap-2 p-0 m-0 border-0"
          >
            <legend class="p-0 mb-1 text-sm text-n-slate-12">
              {{ t('CRM_AI_TOOLS.FORM.KIND') }}
            </legend>
            <div class="grid gap-2 sm:grid-cols-2">
              <label
                v-for="kind in KINDS"
                :key="kind"
                class="flex min-w-0 gap-2 p-3 text-sm border rounded-lg cursor-pointer border-n-weak text-n-slate-12"
                :class="{ 'border-n-brand bg-n-alpha-1': form.kind === kind }"
              >
                <input
                  v-model="form.kind"
                  :data-testid="`ai-tool-kind-${kind}`"
                  type="radio"
                  name="ai-tool-kind"
                  class="mt-0.5 shrink-0"
                  :value="kind"
                />
                <span class="flex flex-col min-w-0 gap-0.5">
                  <span class="font-medium break-words">
                    {{ t(`CRM_AI_TOOLS.KINDS.${kind.toUpperCase()}`) }}
                  </span>
                  <span class="text-xs break-words text-n-slate-11">
                    {{ t(`CRM_AI_TOOLS.KINDS.${kind.toUpperCase()}_HELP`) }}
                  </span>
                </span>
              </label>
            </div>
          </fieldset>
          <label class="flex flex-col gap-1 text-sm text-n-slate-12">
            {{ t('CRM_AI_TOOLS.FORM.NAME') }}
            <input
              v-model="form.name"
              data-testid="ai-tool-name"
              type="text"
              :maxlength="TOOL_LIMITS.NAME"
              :placeholder="t('CRM_AI_TOOLS.FORM.NAME_PLACEHOLDER')"
              :class="fieldClass"
            />
          </label>
          <label class="flex flex-col gap-1 text-sm text-n-slate-12">
            {{ t('CRM_AI_TOOLS.FORM.DESCRIPTION') }}
            <span class="text-xs text-n-slate-11">
              {{ t('CRM_AI_TOOLS.FORM.DESCRIPTION_HELP') }}
            </span>
            <textarea
              v-model="form.description"
              data-testid="ai-tool-description"
              rows="3"
              :maxlength="TOOL_LIMITS.DESCRIPTION"
              :placeholder="t('CRM_AI_TOOLS.FORM.DESCRIPTION_PLACEHOLDER')"
              :class="fieldClass"
            />
          </label>
          <div v-if="saved" class="flex flex-col gap-1 text-xs text-n-slate-11">
            <span
              v-if="saved.ai_name"
              data-testid="ai-tool-ai-name"
              class="[overflow-wrap:anywhere]"
            >
              {{ t('CRM_AI_TOOLS.FORM.AI_NAME', { name: saved.ai_name }) }}
            </span>
            <span
              v-if="usedBy"
              data-testid="ai-tool-used-by"
              class="break-words"
            >
              {{ t('CRM_AI_TOOLS.FORM.USED_BY', { names: usedBy }) }}
            </span>
          </div>
        </section>

        <section class="flex flex-col gap-4">
          <h2 class="mb-0 text-sm font-medium text-n-slate-12">
            {{
              isMcp
                ? t('CRM_AI_TOOLS.FORM.SERVER')
                : t('CRM_AI_TOOLS.FORM.REQUEST')
            }}
          </h2>
          <div
            class="grid gap-4"
            :class="{ 'sm:grid-cols-[8rem_minmax(0,1fr)]': !isMcp }"
          >
            <label
              v-if="!isMcp"
              class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12"
            >
              {{ t('CRM_AI_TOOLS.FORM.METHOD') }}
              <select
                v-model="form.http_method"
                data-testid="ai-tool-method"
                class="ltr:pr-6 rtl:pl-6"
                :class="fieldClass"
              >
                <option v-for="method in METHODS" :key="method" :value="method">
                  {{ method }}
                </option>
              </select>
            </label>
            <label class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12">
              {{
                isMcp
                  ? t('CRM_AI_TOOLS.FORM.MCP_URL')
                  : t('CRM_AI_TOOLS.FORM.URL')
              }}
              <input
                v-model="form.url"
                data-testid="ai-tool-url"
                type="url"
                inputmode="url"
                autocapitalize="off"
                spellcheck="false"
                :maxlength="TOOL_LIMITS.URL"
                :placeholder="
                  isMcp
                    ? t('CRM_AI_TOOLS.FORM.MCP_URL_PLACEHOLDER')
                    : t('CRM_AI_TOOLS.FORM.URL_PLACEHOLDER', {
                        example: EXAMPLE,
                      })
                "
                :class="fieldClass"
              />
            </label>
          </div>
          <p class="mb-0 text-xs break-words text-n-slate-11">
            {{
              isMcp
                ? t('CRM_AI_TOOLS.FORM.MCP_URL_HELP')
                : t('CRM_AI_TOOLS.FORM.URL_HELP', { example: EXAMPLE })
            }}
          </p>

          <div class="grid gap-4 sm:grid-cols-2">
            <label class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12">
              {{ t('CRM_AI_TOOLS.FORM.AUTH') }}
              <select
                v-model="form.auth_type"
                data-testid="ai-tool-auth"
                class="ltr:pr-6 rtl:pl-6"
                :class="fieldClass"
              >
                <option v-for="type in AUTH_TYPES" :key="type" :value="type">
                  {{ t(`CRM_AI_TOOLS.AUTH_TYPES.${type.toUpperCase()}`) }}
                </option>
              </select>
            </label>
            <label
              v-if="form.auth_type === 'header'"
              class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12"
            >
              {{ t('CRM_AI_TOOLS.FORM.HEADER_NAME') }}
              <input
                v-model="form.auth_header_name"
                data-testid="ai-tool-header"
                type="text"
                autocapitalize="off"
                spellcheck="false"
                :maxlength="TOOL_LIMITS.HEADER_NAME"
                :placeholder="t('CRM_AI_TOOLS.FORM.HEADER_PLACEHOLDER')"
                :class="fieldClass"
              />
            </label>
          </div>
          <template v-if="needsSecret">
            <p
              v-if="!encryptionAvailable"
              role="status"
              data-testid="ai-tool-no-encryption"
              class="px-4 py-3 mb-0 text-sm break-words rounded-xl bg-n-amber-3 text-n-amber-12"
            >
              {{ t('CRM_AI_TOOLS.ENCRYPTION_OFF') }}
            </p>
            <label class="flex flex-col gap-1 text-sm text-n-slate-12">
              {{
                form.auth_type === 'bearer'
                  ? t('CRM_AI_TOOLS.FORM.SECRET_BEARER')
                  : t('CRM_AI_TOOLS.FORM.SECRET_HEADER')
              }}
              <input
                v-model="form.secret"
                data-testid="ai-tool-secret"
                type="password"
                autocomplete="new-password"
                spellcheck="false"
                :maxlength="TOOL_LIMITS.SECRET"
                :placeholder="t('CRM_AI_TOOLS.FORM.SECRET_PLACEHOLDER')"
                :class="fieldClass"
              />
              <span
                v-if="hasSavedSecret"
                data-testid="ai-tool-secret-saved"
                class="text-xs break-words text-n-slate-11"
              >
                {{
                  t('CRM_AI_TOOLS.FORM.SECRET_SAVED', {
                    hint: saved.secret_hint
                      ? `••••${saved.secret_hint}`
                      : '••••',
                  })
                }}
              </span>
              <span class="text-xs text-n-slate-11">
                {{ t('CRM_AI_TOOLS.FORM.SECRET_HELP') }}
              </span>
            </label>
          </template>
        </section>

        <AiToolMcpPicker
          v-if="isMcp"
          v-model="form.mcp_tools"
          :tool-id="saved?.id"
          :server="config"
        />
        <AiToolParameters
          v-else
          v-model="form.parameters"
          :field-class="fieldClass"
        />

        <section v-if="!isMcp" class="flex flex-col gap-2">
          <label
            v-if="hasBody(form.http_method)"
            class="flex flex-col gap-1 text-sm text-n-slate-12"
          >
            {{ t('CRM_AI_TOOLS.FORM.BODY') }}
            <textarea
              v-model="form.body_template"
              data-testid="ai-tool-body"
              rows="5"
              spellcheck="false"
              :maxlength="TOOL_LIMITS.BODY_TEMPLATE"
              :placeholder="BODY_EXAMPLE"
              class="font-mono"
              :class="fieldClass"
            />
            <span class="text-xs break-words text-n-slate-11">
              {{ t('CRM_AI_TOOLS.FORM.BODY_HELP', { example: EXAMPLE }) }}
            </span>
          </label>
          <p v-else class="mb-0 text-xs text-n-slate-11">
            {{ t('CRM_AI_TOOLS.FORM.QUERY_HELP') }}
          </p>
        </section>
      </form>

      <AiToolTest
        v-if="!isMcp"
        :key="toolId || 'new'"
        :tool-id="saved?.id"
        :tool="config"
        :field-class="fieldClass"
      />

      <!-- Reaches the edge of the screen, past the padding of the page, and on
           phones leaves the corner to the floating menu button. -->
      <div
        class="sticky z-10 flex flex-col gap-2 py-3 -bottom-24 md:-bottom-8 ps-16 md:ps-0 border-t border-n-weak bg-n-surface-1"
      >
        <p
          v-if="errorMessage"
          role="alert"
          data-testid="ai-tool-error"
          class="mb-0 text-sm break-words text-n-ruby-11"
        >
          {{ errorMessage }}
        </p>
        <p v-if="!isEditing" class="mb-0 text-xs text-n-slate-11">
          {{ t('CRM_AI_TOOLS.FORM.CREATE_HELP') }}
        </p>
        <div class="flex flex-wrap gap-2">
          <Button
            data-testid="ai-tool-save"
            :label="
              isEditing
                ? t('CRM_AI_TOOLS.FORM.SAVE')
                : t('CRM_AI_TOOLS.FORM.CREATE')
            "
            type="button"
            size="sm"
            :is-loading="isSaving"
            :disabled="isSaving || (isEditing && !hasChanges)"
            @click="submit"
          />
          <Button
            v-if="!isEditing"
            :label="t('CRM_AI_AGENTS.CANCEL')"
            variant="faded"
            color="slate"
            type="button"
            size="sm"
            @click="vueRouter.push(accountScopedRoute(ROUTES.TOOLS))"
          />
        </div>
      </div>
    </template>
  </CrmPageLayout>
</template>
