<script setup>
import { computed, inject, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import CodeBlock from './CodeBlock.vue';
import { schemaOf, childrenOf } from '../helpers/openapi';
import { parameterSample, sendRequest } from '../helpers/request';

const props = defineProps({
  doc: { type: Object, required: true },
  operation: { type: Object, required: true },
  base: { type: String, required: true },
});

const emit = defineEmits(['close']);

const INPUT =
  'w-full h-9 px-3 text-sm rounded-lg border-0 outline outline-1 outline-n-weak bg-n-alpha-black2 text-n-slate-12 placeholder:text-n-slate-10 focus:outline-n-brand reset-base !mb-0';

const { t } = useI18n();
// Kept only in the memory of this page: never in storage, in a cookie or in an address.
const token = inject('token');
const accountId = inject('accountId');

const dialog = ref(null);
const isSending = ref(false);
const error = ref('');
const result = ref(null);

const isMultipart = computed(
  () => props.operation.body?.type === 'multipart/form-data'
);
const needsToken = computed(() => props.operation.access.length > 0);
const isWrite = computed(() => props.operation.method !== 'get');

const parameters = computed(() =>
  props.operation.parameters
    .filter(one => ['path', 'query'].includes(one.in))
    .map(one => ({
      ...one,
      required: one.in === 'path' || one.required,
      options: schemaOf(props.doc, one.schema).enum?.filter(Boolean),
      placeholder: parameterSample(one),
    }))
);
const values = reactive(
  Object.fromEntries(
    parameters.value.map(({ name, in: place, schema }) => [
      name,
      (name === 'account_id' && accountId.value) ||
        (place === 'query' && schema?.default) ||
        '',
    ])
  )
);

const json = ref(
  props.operation.body && !isMultipart.value
    ? JSON.stringify(props.operation.body.example, null, 2)
    : ''
);
const formFields = computed(() =>
  isMultipart.value
    ? childrenOf(props.doc, props.operation.body.schema).map(
        ({ name, field, required }) => {
          const schema = schemaOf(props.doc, field);
          return { name, required, isFile: schema.format === 'binary' };
        }
      )
    : []
);
const form = reactive({});

const problem = () => {
  const missing = parameters.value
    .filter(({ name, required }) => required && !String(values[name]).trim())
    .map(({ name }) => name);
  if (needsToken.value && !token.value.trim())
    missing.unshift(t('API_REFERENCE.TRY.TOKEN'));
  if (missing.length)
    return t('API_REFERENCE.TRY.MISSING', { names: missing.join(', ') });
  try {
    if (json.value.trim()) JSON.parse(json.value);
    return '';
  } catch {
    return t('API_REFERENCE.TRY.INVALID_JSON');
  }
};

const send = async () => {
  dialog.value?.close();
  isSending.value = true;
  result.value = null;
  try {
    result.value = await sendRequest({
      operation: props.operation,
      base: props.base,
      values,
      token: token.value.trim(),
      body: isMultipart.value ? form : json.value,
    });
  } catch {
    error.value = t('API_REFERENCE.TRY.FAILED');
  } finally {
    isSending.value = false;
  }
};

const submit = () => {
  error.value = problem();
  if (error.value) return;
  if (values.account_id) accountId.value = values.account_id;
  if (isWrite.value) dialog.value.showModal();
  else send();
};

const saveFile = () => {
  const link = document.createElement('a');
  link.href = URL.createObjectURL(result.value.file);
  link.download = props.operation.id;
  link.click();
  URL.revokeObjectURL(link.href);
};
</script>

<template>
  <section
    class="p-4 rounded-xl border border-n-weak bg-n-solid-1 sm:p-5"
    data-testid="api-try"
  >
    <header class="flex items-center justify-between gap-2 mb-1">
      <h2 class="m-0 text-base font-medium text-n-slate-12">
        {{ t('API_REFERENCE.TRY.TITLE') }}
      </h2>
      <Button
        icon="i-lucide-x"
        ghost
        slate
        sm
        type="button"
        :aria-label="t('API_REFERENCE.TRY.CLOSE')"
        @click="emit('close')"
      />
    </header>
    <p class="mt-0 mb-4 text-sm text-n-slate-11">
      {{ t('API_REFERENCE.TRY.NOTICE') }}
    </p>

    <form
      class="flex flex-col gap-4"
      autocomplete="off"
      novalidate
      @submit.prevent="submit"
    >
      <label v-if="needsToken" class="block m-0">
        <span class="block mb-1 text-sm font-medium text-n-slate-12">
          {{ t('API_REFERENCE.TRY.TOKEN') }}
        </span>
        <input
          v-model="token"
          type="password"
          autocomplete="off"
          autocapitalize="off"
          spellcheck="false"
          :class="INPUT"
          data-testid="api-try-token"
        />
        <span class="block mt-1 text-xs font-normal text-n-slate-11">
          {{ t('API_REFERENCE.TRY.TOKEN_HELP') }}
        </span>
      </label>

      <div v-if="parameters.length" class="grid gap-3 sm:grid-cols-2">
        <label
          v-for="parameter in parameters"
          :key="parameter.name"
          class="block m-0 min-w-0"
        >
          <span class="flex flex-wrap items-baseline gap-x-2 mb-1">
            <code class="font-mono text-xs font-semibold text-n-slate-12">
              {{ parameter.name }}
            </code>
            <span class="text-xs font-normal text-n-slate-11">
              {{
                parameter.required
                  ? t('API_REFERENCE.PARAMETERS.REQUIRED')
                  : t('API_REFERENCE.PARAMETERS.OPTIONAL')
              }}
            </span>
          </span>
          <select
            v-if="parameter.options?.length"
            v-model="values[parameter.name]"
            :class="INPUT"
          >
            <option value="" />
            <option
              v-for="option in parameter.options"
              :key="option"
              :value="option"
            >
              {{ option }}
            </option>
          </select>
          <input
            v-else
            v-model="values[parameter.name]"
            type="text"
            :placeholder="parameter.placeholder"
            :class="INPUT"
          />
        </label>
      </div>

      <label v-if="operation.body && !isMultipart" class="block m-0">
        <span class="block mb-1 text-sm font-medium text-n-slate-12">
          {{ t('API_REFERENCE.TRY.BODY') }}
        </span>
        <textarea
          v-model="json"
          rows="10"
          spellcheck="false"
          class="!h-auto py-2 font-mono !text-xs leading-5 resize-y"
          :class="INPUT"
        />
      </label>

      <div v-if="formFields.length" class="grid gap-3 sm:grid-cols-2">
        <label
          v-for="field in formFields"
          :key="field.name"
          class="block m-0 min-w-0"
        >
          <code class="block mb-1 font-mono text-xs font-semibold">
            {{ field.name }}
          </code>
          <input
            v-if="field.isFile"
            type="file"
            class="w-full text-xs text-n-slate-11"
            @change="form[field.name] = $event.target.files[0]"
          />
          <input v-else v-model="form[field.name]" type="text" :class="INPUT" />
        </label>
      </div>

      <p v-if="error" role="alert" class="m-0 text-sm text-n-ruby-11">
        {{ error }}
      </p>
      <Button
        type="submit"
        class="self-start"
        icon="i-lucide-send"
        :is-loading="isSending"
        :disabled="isSending"
        :label="
          isSending
            ? t('API_REFERENCE.TRY.SENDING')
            : t('API_REFERENCE.TRY.SEND')
        "
        data-testid="api-try-send"
      />
    </form>

    <div
      v-if="result"
      class="mt-5"
      aria-live="polite"
      data-testid="api-try-result"
    >
      <p class="flex items-center gap-2 mt-0 mb-2 text-sm text-n-slate-12">
        {{ t('API_REFERENCE.TRY.RESULT') }}
        <span
          class="px-2 py-0.5 rounded-md font-mono text-xs font-semibold"
          :class="
            result.ok
              ? 'bg-n-teal-3 text-n-teal-11'
              : 'bg-n-ruby-3 text-n-ruby-11'
          "
        >
          {{ result.status }}
        </span>
        <span class="text-xs text-n-slate-11">
          {{ t('API_REFERENCE.TRY.TIME', { time: result.time }) }}
        </span>
      </p>
      <Button
        v-if="result.file"
        type="button"
        slate
        sm
        icon="i-lucide-download"
        :label="t('API_REFERENCE.TRY.SAVE_FILE')"
        @click="saveFile"
      />
      <CodeBlock
        v-else-if="result.text"
        :code="result.text"
        :title="result.type"
      />
      <p v-else class="m-0 text-sm text-n-slate-11">
        {{ t('API_REFERENCE.TRY.NO_CONTENT') }}
      </p>
    </div>

    <dialog
      ref="dialog"
      class="p-6 w-full max-w-sm rounded-xl border border-n-weak bg-n-solid-2 text-n-slate-12 backdrop:bg-black/50"
      data-testid="api-try-confirm"
    >
      <h2 class="mt-0 mb-2 text-base font-medium">
        {{ t('API_REFERENCE.TRY.CONFIRM_TITLE') }}
      </h2>
      <p class="mt-0 mb-3 text-sm text-n-slate-11">
        {{
          operation.method === 'delete'
            ? t('API_REFERENCE.TRY.CONFIRM_DELETE')
            : t('API_REFERENCE.TRY.CONFIRM_WRITE')
        }}
      </p>
      <p class="mt-0 mb-5 text-sm font-medium">{{ operation.summary }}</p>
      <div class="flex flex-wrap justify-end gap-2">
        <Button
          type="button"
          slate
          faded
          :label="t('API_REFERENCE.TRY.CANCEL')"
          @click="dialog.close()"
        />
        <Button
          type="button"
          :ruby="operation.method === 'delete'"
          :label="t('API_REFERENCE.TRY.CONFIRM')"
          data-testid="api-try-confirm-send"
          @click="send"
        />
      </div>
    </dialog>
  </section>
</template>
