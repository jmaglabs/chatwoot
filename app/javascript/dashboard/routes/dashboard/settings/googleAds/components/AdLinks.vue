<script setup>
// Tracked links of the Google ads: the page each ad opens, whose button goes to
// the WhatsApp of an inbox with a code that tells which ad brought the person.
// They work without the Google login, that only reads the spend.
import { computed, onMounted, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import AdLinksAPI from 'dashboard/api/adLinks';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';

const MAX_DESCRIPTION = 500;
const MAX_MESSAGE = 300;

const { t } = useI18n();

const isLoading = ref(true);
const loadFailed = ref(false);
const links = ref([]);
const meta = ref({ inboxes: [], url_suffix: '', max_links: 0 });
const busy = ref('');
const error = ref('');
const deleteDialog = ref(null);
const toDelete = ref(null);

// Link in the form: { id: null, ... } for a new one.
const form = ref(null);

const inboxOptions = computed(() =>
  meta.value.inboxes.map(inbox => ({
    value: inbox.id,
    label: `${inbox.name} (+${inbox.phone})`,
  }))
);
const canSave = computed(
  () =>
    form.value.name.trim() &&
    form.value.title.trim() &&
    form.value.message.trim() &&
    form.value.inbox_id
);
const isFull = computed(() => links.value.length >= meta.value.max_links);

async function load() {
  isLoading.value = true;
  loadFailed.value = false;
  try {
    const { data } = await AdLinksAPI.get();
    links.value = data.payload;
    meta.value = data.meta;
  } catch {
    loadFailed.value = true;
  } finally {
    isLoading.value = false;
  }
}

const openForm = (link = null) => {
  error.value = '';
  form.value = reactive({
    id: link?.id || null,
    name: link?.name || '',
    title: link?.title || '',
    description: link?.description || '',
    message: link?.message || t('GOOGLE_ADS.LINKS.FORM.MESSAGE_DEFAULT'),
    inbox_id: link?.inbox_id || meta.value.inboxes[0]?.id || '',
  });
};

const closeForm = () => {
  form.value = null;
  error.value = '';
};

async function request(key, action, fallback = 'GOOGLE_ADS.SAVE_ERROR') {
  if (busy.value) return;
  busy.value = key;
  error.value = '';
  try {
    await action();
  } catch (e) {
    error.value = e?.response?.data?.message || t(fallback);
  } finally {
    busy.value = '';
  }
}

const save = () =>
  request('save', async () => {
    const { id, ...attributes } = form.value;
    const { data } = id
      ? await AdLinksAPI.update(id, attributes)
      : await AdLinksAPI.create(attributes);
    links.value = id
      ? links.value.map(link => (link.id === id ? data.payload : link))
      : [data.payload, ...links.value];
    closeForm();
    useAlert(t('GOOGLE_ADS.SAVED'));
  });

const askDelete = link => {
  toDelete.value = link;
  deleteDialog.value.open();
};

const destroy = () =>
  request(
    'delete',
    async () => {
      await AdLinksAPI.delete(toDelete.value.id);
      links.value = links.value.filter(link => link.id !== toDelete.value.id);
      useAlert(t('GOOGLE_ADS.LINKS.DELETED'));
    },
    'GOOGLE_ADS.LINKS.DELETE_ERROR'
  ).then(() => deleteDialog.value.close());

const copy = async text => {
  try {
    await copyTextToClipboard(text);
    useAlert(t('GOOGLE_ADS.LINKS.COPIED'));
  } catch {
    useAlert(t('GOOGLE_ADS.LINKS.COPY_ERROR'));
  }
};

const results = link =>
  [
    t(
      'GOOGLE_ADS.LINKS.CLICKS',
      { count: link.clicks_count },
      link.clicks_count
    ),
    t(
      'GOOGLE_ADS.LINKS.CONVERSATIONS',
      { count: link.conversations_count },
      link.conversations_count
    ),
  ].join(' · ');

onMounted(load);
</script>

<template>
  <section
    class="flex flex-col gap-4 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
    data-testid="ad-links"
  >
    <div class="flex flex-col gap-1">
      <h3 class="mb-0 text-heading-2 text-n-slate-12">
        {{ t('GOOGLE_ADS.LINKS.TITLE') }}
      </h3>
      <p class="mb-0 text-body-main text-n-slate-11">
        {{ t('GOOGLE_ADS.LINKS.DESCRIPTION') }}
      </p>
    </div>

    <div
      v-if="isLoading"
      class="flex items-center gap-2 text-n-slate-11 text-body-main"
    >
      <Spinner />
      {{ t('GOOGLE_ADS.LOADING') }}
    </div>

    <div
      v-else-if="loadFailed"
      role="alert"
      class="flex flex-wrap items-center justify-between gap-3 px-4 py-3 rounded-xl bg-n-ruby-3 text-n-ruby-11 text-body-main"
    >
      <span>{{ t('GOOGLE_ADS.LINKS.LOAD_ERROR') }}</span>
      <NextButton
        data-testid="ad-links-retry"
        :label="t('GOOGLE_ADS.RETRY')"
        slate
        faded
        sm
        @click="load"
      />
    </div>

    <form
      v-else-if="form"
      class="flex flex-col gap-4 [&_p]:whitespace-normal [&_p]:overflow-visible"
      data-testid="ad-links-form"
      @submit.prevent="save"
    >
      <Input
        id="ad-link-name"
        v-model="form.name"
        :label="t('GOOGLE_ADS.LINKS.FORM.NAME')"
        :message="t('GOOGLE_ADS.LINKS.FORM.NAME_HELP')"
        :disabled="!!busy"
        maxlength="100"
        autofocus
      />
      <div class="flex flex-col min-w-0 gap-1">
        <label
          for="ad-link-inbox"
          class="mb-0.5 text-sm font-medium text-n-slate-12"
        >
          {{ t('GOOGLE_ADS.LINKS.FORM.INBOX') }}
        </label>
        <Select
          id="ad-link-inbox"
          v-model="form.inbox_id"
          :options="inboxOptions"
          :disabled="!!busy"
          class="!w-full [&>select]:w-full [&>select]:truncate"
        />
      </div>
      <Input
        id="ad-link-title"
        v-model="form.title"
        :label="t('GOOGLE_ADS.LINKS.FORM.PAGE_TITLE')"
        :message="t('GOOGLE_ADS.LINKS.FORM.PAGE_TITLE_HELP')"
        :disabled="!!busy"
        maxlength="100"
      />
      <TextArea
        id="ad-link-description"
        v-model="form.description"
        :label="t('GOOGLE_ADS.LINKS.FORM.PAGE_TEXT')"
        :message="t('GOOGLE_ADS.LINKS.FORM.PAGE_TEXT_HELP')"
        :max-length="MAX_DESCRIPTION"
        :disabled="!!busy"
        auto-height
        show-character-count
      />
      <TextArea
        id="ad-link-message"
        v-model="form.message"
        :label="t('GOOGLE_ADS.LINKS.FORM.MESSAGE')"
        :message="t('GOOGLE_ADS.LINKS.FORM.MESSAGE_HELP')"
        :max-length="MAX_MESSAGE"
        :disabled="!!busy"
        auto-height
        show-character-count
      />
      <div class="flex flex-wrap gap-2">
        <NextButton
          type="submit"
          data-testid="ad-links-save"
          :label="t('GOOGLE_ADS.LINKS.FORM.SAVE')"
          :is-loading="busy === 'save'"
          :disabled="!!busy || !canSave"
        />
        <NextButton
          type="button"
          data-testid="ad-links-cancel"
          :label="t('GOOGLE_ADS.LINKS.FORM.CANCEL')"
          slate
          ghost
          :disabled="!!busy"
          @click="closeForm"
        />
      </div>
    </form>

    <template v-else>
      <p
        v-if="!meta.inboxes.length"
        class="px-4 py-3 mb-0 break-words rounded-xl bg-n-amber-3 text-n-amber-11 text-body-main"
        data-testid="ad-links-no-inbox"
      >
        {{ t('GOOGLE_ADS.LINKS.NO_INBOX') }}
      </p>
      <p
        v-else-if="!links.length"
        class="mb-0 text-body-main text-n-slate-11"
        data-testid="ad-links-empty"
      >
        {{ t('GOOGLE_ADS.LINKS.EMPTY') }}
      </p>

      <div
        v-for="link in links"
        :key="link.id"
        class="flex flex-col min-w-0 gap-2 p-3 rounded-lg bg-n-alpha-1"
        :data-testid="`ad-link-${link.id}`"
      >
        <div class="flex flex-col gap-0.5 min-w-0">
          <span class="break-words text-heading-3 text-n-slate-12">
            {{ link.name }}
          </span>
          <span class="break-words text-label-small text-n-slate-11">
            {{ t('GOOGLE_ADS.LINKS.OPENS', { inbox: link.inbox_name }) }}
          </span>
        </div>
        <a
          :href="link.url"
          target="_blank"
          rel="noopener noreferrer"
          class="text-body-main text-n-blue-11 [overflow-wrap:anywhere]"
        >
          {{ link.url }}
        </a>
        <span class="text-body-main text-n-slate-11">
          {{ results(link) }}
        </span>
        <div class="flex flex-wrap gap-2">
          <NextButton
            :data-testid="`ad-link-copy-${link.id}`"
            :label="t('GOOGLE_ADS.LINKS.COPY_URL')"
            icon="i-lucide-copy"
            slate
            faded
            sm
            @click="copy(link.url)"
          />
          <NextButton
            :data-testid="`ad-link-edit-${link.id}`"
            :label="t('GOOGLE_ADS.LINKS.EDIT')"
            slate
            ghost
            sm
            :disabled="!!busy"
            @click="openForm(link)"
          />
          <NextButton
            :data-testid="`ad-link-delete-${link.id}`"
            :label="t('GOOGLE_ADS.LINKS.DELETE')"
            ruby
            ghost
            sm
            :disabled="!!busy"
            @click="askDelete(link)"
          />
        </div>
      </div>

      <div
        v-if="links.length"
        class="flex flex-col min-w-0 gap-2"
        data-testid="ad-links-how"
      >
        <h4 class="mb-0 text-heading-3 text-n-slate-12">
          {{ t('GOOGLE_ADS.LINKS.HOW.TITLE') }}
        </h4>
        <ol
          class="flex flex-col gap-1 mb-0 list-decimal ps-5 text-body-main text-n-slate-11"
        >
          <li>{{ t('GOOGLE_ADS.LINKS.HOW.URL') }}</li>
          <li>{{ t('GOOGLE_ADS.LINKS.HOW.SUFFIX') }}</li>
          <li>{{ t('GOOGLE_ADS.LINKS.HOW.TAGGING') }}</li>
        </ol>
        <div class="flex flex-wrap items-center gap-2">
          <code
            class="min-w-0 px-2 py-1 rounded-md bg-n-alpha-2 text-n-slate-12 text-label-small [overflow-wrap:anywhere]"
          >
            {{ meta.url_suffix }}
          </code>
          <NextButton
            data-testid="ad-links-copy-suffix"
            :label="t('GOOGLE_ADS.LINKS.COPY_SUFFIX')"
            icon="i-lucide-copy"
            slate
            faded
            sm
            @click="copy(meta.url_suffix)"
          />
        </div>
        <p class="mb-0 text-label-small text-n-slate-11">
          {{ t('GOOGLE_ADS.LINKS.HOW.LIMITS') }}
        </p>
      </div>

      <div v-if="meta.inboxes.length" class="flex flex-col items-start gap-2">
        <p
          v-if="isFull"
          id="ad-links-full"
          class="mb-0 break-words text-body-main text-n-slate-11"
          data-testid="ad-links-full"
        >
          {{ t('GOOGLE_ADS.LINKS.FULL', { max: meta.max_links }) }}
        </p>
        <NextButton
          data-testid="ad-links-new"
          :label="t('GOOGLE_ADS.LINKS.NEW')"
          :slate="links.length > 0"
          :faded="links.length > 0"
          :disabled="!!busy || isFull"
          :aria-describedby="isFull ? 'ad-links-full' : undefined"
          @click="openForm()"
        />
      </div>
    </template>

    <p
      v-if="error"
      role="alert"
      class="mb-0 break-words text-body-main text-n-ruby-11"
      data-testid="ad-links-error"
    >
      {{ error }}
    </p>

    <Dialog
      ref="deleteDialog"
      type="alert"
      :title="t('GOOGLE_ADS.LINKS.DELETE_TITLE', { name: toDelete?.name })"
      :description="t('GOOGLE_ADS.LINKS.DELETE_DESCRIPTION')"
      :confirm-button-label="t('GOOGLE_ADS.LINKS.DELETE')"
      :is-loading="busy === 'delete'"
      @confirm="destroy"
    />
  </section>
</template>
