<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import AccessBox from './AccessBox.vue';
import CodeBlock from './CodeBlock.vue';
import CodeSample from './CodeSample.vue';
import MarkdownText from './MarkdownText.vue';
import MethodBadge from './MethodBadge.vue';
import SchemaFields from './SchemaFields.vue';
import TryIt from './TryIt.vue';

const props = defineProps({
  doc: { type: Object, required: true },
  operation: { type: Object, required: true },
  base: { type: String, required: true },
  testBase: { type: String, required: true },
});

const { t } = useI18n();
const isTrying = ref(false);
const openCode = ref('');

const pathParts = computed(() => props.operation.path.match(/\/[^/]*/g));
const parameterGroups = computed(() =>
  [
    ['path', 'PATH'],
    ['query', 'QUERY'],
    ['header', 'HEADER'],
  ]
    .map(([place, key]) => ({
      key,
      fields: props.operation.parameters
        .filter(one => one.in === place)
        .map(({ name, schema, required, description }) => ({
          name,
          field: schema || {},
          required: required || place === 'path',
          description,
        })),
    }))
    .filter(({ fields }) => fields.length)
);

const goodResponse = computed(() =>
  props.operation.responses.find(({ code }) => code.startsWith('2'))
);
const responseExample = computed(() => {
  const content = goodResponse.value?.content;
  if (!content || content.isFile || content.example === undefined) return '';
  return typeof content.example === 'string'
    ? content.example
    : JSON.stringify(content.example, null, 2);
});

watch(
  () => props.operation.id,
  () => {
    isTrying.value = false;
    openCode.value = goodResponse.value?.code || '';
  },
  { immediate: true }
);
</script>

<template>
  <article class="grid gap-8 xl:grid-cols-[minmax(0,1fr)_26rem]">
    <div class="min-w-0">
      <p class="mt-0 mb-1 text-sm text-n-slate-11">{{ operation.tag }}</p>
      <h1
        class="flex flex-wrap items-center gap-x-3 gap-y-1 mt-0 mb-3 text-2xl font-semibold text-n-slate-12"
      >
        {{ operation.summary }}
        <span
          v-if="operation.isNew"
          class="px-2 py-0.5 text-xs font-medium rounded-md bg-n-blue-3 text-n-blue-11"
        >
          {{ t('API_REFERENCE.NEW') }}
        </span>
      </h1>
      <div
        class="flex flex-wrap items-center gap-3 p-2 ps-3 mb-4 rounded-xl border border-n-weak bg-n-solid-1"
      >
        <MethodBadge :method="operation.method" />
        <code
          class="flex-1 font-mono text-[13px] break-words min-w-[10rem] text-n-slate-12"
        >
          <!-- Breaks the line before a slash, not in the middle of a name. -->
          <template v-for="(part, index) in pathParts" :key="index">
            <wbr />{{ part }}
          </template>
        </code>
        <Button
          sm
          type="button"
          icon="i-lucide-play"
          :label="t('API_REFERENCE.TRY.OPEN')"
          data-testid="api-try-open"
          @click="isTrying = !isTrying"
        />
      </div>
      <AccessBox :operation="operation" class="mb-5" />
      <MarkdownText
        v-if="operation.description"
        :text="operation.description"
        class="mb-6 !text-[15px]"
      />

      <TryIt
        v-if="isTrying"
        :key="operation.id"
        :doc="doc"
        :operation="operation"
        :base="testBase"
        class="mb-8"
        @close="isTrying = false"
      />

      <section v-for="group in parameterGroups" :key="group.key" class="mb-8">
        <h2
          class="pb-2 m-0 text-base font-medium border-b border-n-weak text-n-slate-12"
        >
          {{ t(`API_REFERENCE.PARAMETERS.${group.key}`) }}
        </h2>
        <SchemaFields :doc="doc" :fields="group.fields" show-required />
      </section>

      <section v-if="operation.body" class="mb-8">
        <h2
          class="flex flex-wrap items-baseline justify-between gap-2 pb-2 m-0 text-base font-medium border-b border-n-weak text-n-slate-12"
        >
          {{ t('API_REFERENCE.PARAMETERS.BODY') }}
          <code class="font-mono text-xs font-normal text-n-slate-11">
            {{ operation.body.type }}
          </code>
        </h2>
        <SchemaFields
          :key="operation.id"
          :doc="doc"
          :schema="operation.body.schema"
          show-required
        />
      </section>

      <section>
        <h2 class="mt-0 mb-3 text-base font-medium text-n-slate-12">
          {{ t('API_REFERENCE.RESPONSES.TITLE') }}
        </h2>
        <div
          class="rounded-xl border divide-y border-n-weak divide-n-weak bg-n-solid-1"
        >
          <div v-for="response in operation.responses" :key="response.code">
            <button
              type="button"
              class="flex items-start w-full gap-3 px-4 py-3 text-start"
              :aria-expanded="openCode === response.code"
              @click="
                openCode = openCode === response.code ? '' : response.code
              "
            >
              <span
                class="font-mono text-sm font-semibold"
                :class="
                  response.code.startsWith('2')
                    ? 'text-n-teal-11'
                    : 'text-n-ruby-11'
                "
              >
                {{ response.code }}
              </span>
              <MarkdownText
                :text="response.description"
                class="flex-1 min-w-0 text-n-slate-11"
              />
              <span
                class="mt-0.5 transition-transform shrink-0 size-4 text-n-slate-10 i-lucide-chevron-down"
                :class="openCode === response.code && 'rotate-180'"
              />
            </button>
            <div
              v-if="openCode === response.code"
              class="px-4 pb-2 border-t border-n-weak"
            >
              <p
                v-if="!response.content || response.content.isFile"
                class="my-3 text-sm text-n-slate-11"
              >
                {{
                  response.content
                    ? t('API_REFERENCE.RESPONSES.FILE')
                    : t('API_REFERENCE.RESPONSES.EMPTY')
                }}
              </p>
              <SchemaFields
                v-else
                :key="`${operation.id}-${response.code}`"
                :doc="doc"
                :schema="response.content.schema"
              />
            </div>
          </div>
        </div>
      </section>
    </div>

    <aside
      class="flex flex-col min-w-0 gap-4 xl:sticky xl:top-20 xl:self-start"
    >
      <CodeSample
        :operation="operation"
        :base="base"
        data-testid="api-sample"
      />
      <CodeBlock
        v-if="responseExample"
        :code="responseExample"
        :title="`${t('API_REFERENCE.RESPONSES.EXAMPLE')}, ${goodResponse.code}`"
      />
    </aside>
  </article>
</template>
