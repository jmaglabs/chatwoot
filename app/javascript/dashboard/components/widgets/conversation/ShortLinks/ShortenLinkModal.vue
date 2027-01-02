<script setup>
// "Encurtar link" of the reply box: makes a short link, or picks one already
// made, and hands its address to the message being written.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useDebounceFn } from '@vueuse/core';
import { useAlert } from 'dashboard/composables';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import ShortLinksAPI from 'dashboard/api/shortLinks';
import {
  EXACT_TEXT,
  MAX_TITLE,
  MAX_URL,
  linkLabel,
  plainAddress,
} from 'dashboard/helper/shortLinks';

import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';

const emit = defineEmits(['insert']);

const SEARCH_DELAY = 300;
const SHOWN = 5;

const { t } = useI18n();
const { run, abort, isPending } = useAbortableRequest();

const dialogRef = ref(null);
const destination = ref('');
const title = ref('');
const attempted = ref(false);
const isSaving = ref(false);
const error = ref('');
// What the server refused in the address: told under its field.
const refusedDestination = ref('');

// The active links already made, the most recent first.
const search = ref('');
const existing = ref([]);
const hasLinks = ref(false);
const hasLoadFailed = ref(false);

const destinationError = computed(() =>
  attempted.value && !destination.value.trim()
    ? t('SHORT_LINKS.FORM.DESTINATION_REQUIRED')
    : refusedDestination.value
);

const forgetRefusal = () => {
  error.value = '';
  refusedDestination.value = '';
};

const loadExisting = async () => {
  hasLoadFailed.value = false;
  try {
    const response = await run(signal =>
      ShortLinksAPI.get({
        q: search.value.trim() || undefined,
        state: 'on',
        signal,
      })
    );
    if (!response) return;
    existing.value = response.data.payload.slice(0, SHOWN);
    hasLinks.value = response.data.meta.total > 0;
  } catch {
    hasLoadFailed.value = true;
  }
};

// Closed first: nothing under an open dialog takes the focus, and the cursor
// has to go back to the message, right after the link.
const use = link => {
  dialogRef.value?.close();
  emit('insert', link.short_url);
  useAlert(t('SHORT_LINKS.REPLY.INSERTED'));
};

const shorten = async () => {
  if (isSaving.value) return;
  attempted.value = true;
  forgetRefusal();
  if (destinationError.value) return;
  isSaving.value = true;
  try {
    const { data } = await ShortLinksAPI.create({
      destination_url: destination.value.trim(),
      title: title.value.trim(),
    });
    use(data.payload);
  } catch (refused) {
    const answer = refused?.response?.data;
    const message = answer?.message || t('SHORT_LINKS.REPLY.ERROR');
    if (answer?.attributes?.includes('destination_url')) {
      refusedDestination.value = message;
    } else {
      error.value = message;
    }
  } finally {
    isSaving.value = false;
  }
};

const close = () => dialogRef.value?.close();

const open = () => {
  destination.value = '';
  title.value = '';
  search.value = '';
  attempted.value = false;
  forgetRefusal();
  existing.value = [];
  hasLinks.value = false;
  dialogRef.value?.open();
  loadExisting();
};

watch(search, useDebounceFn(loadExisting, SEARCH_DELAY));

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialogRef"
    :title="t('SHORT_LINKS.REPLY.TITLE')"
    :description="t('SHORT_LINKS.REPLY.DESCRIPTION')"
    width="lg"
    overflow-y-auto
    @confirm="shorten"
    @close="abort"
  >
    <div
      class="flex flex-col min-w-0 gap-4"
      :class="EXACT_TEXT"
      data-testid="shorten-link"
    >
      <Input
        v-model="destination"
        inputmode="url"
        autocomplete="off"
        autocapitalize="off"
        spellcheck="false"
        autofocus
        :label="t('SHORT_LINKS.REPLY.DESTINATION')"
        :placeholder="t('SHORT_LINKS.REPLY.DESTINATION_PLACEHOLDER')"
        :maxlength="MAX_URL"
        :message="destinationError"
        :message-type="destinationError ? 'error' : 'info'"
        data-testid="shorten-link-destination"
        @input="forgetRefusal"
      />
      <Input
        v-model="title"
        :label="t('SHORT_LINKS.REPLY.NAME')"
        :placeholder="t('SHORT_LINKS.REPLY.NAME_PLACEHOLDER')"
        :maxlength="MAX_TITLE"
        data-testid="shorten-link-name"
      />
      <p
        v-if="error"
        role="alert"
        class="mb-0 text-sm break-words text-n-ruby-11"
        data-testid="shorten-link-error"
      >
        {{ error }}
      </p>

      <section
        v-if="hasLinks || hasLoadFailed"
        class="flex flex-col min-w-0 gap-2 pt-4 border-t border-n-weak"
        data-testid="shorten-link-existing"
      >
        <h4 class="mb-0 text-sm font-medium text-n-slate-12">
          {{ t('SHORT_LINKS.REPLY.EXISTING.TITLE') }}
        </h4>
        <Input
          v-model="search"
          type="search"
          size="sm"
          :placeholder="t('SHORT_LINKS.REPLY.EXISTING.SEARCH')"
          :aria-label="t('SHORT_LINKS.REPLY.EXISTING.SEARCH')"
          data-testid="shorten-link-search"
          @keydown.enter.prevent
        />
        <p
          v-if="hasLoadFailed"
          role="alert"
          class="mb-0 text-sm text-n-ruby-11"
        >
          {{ t('SHORT_LINKS.REPLY.EXISTING.LOAD_ERROR') }}
        </p>
        <ul
          v-else-if="existing.length"
          class="flex flex-col p-0 m-0 list-none divide-y divide-n-weak"
          :class="{ 'opacity-60': isPending }"
          :aria-busy="isPending"
        >
          <li
            v-for="link in existing"
            :key="link.id"
            class="flex items-center min-w-0 gap-3 py-2"
            data-testid="shorten-link-option"
          >
            <span class="flex flex-col flex-1 min-w-0">
              <span class="text-sm text-n-slate-12 [overflow-wrap:anywhere]">
                {{ linkLabel(link) }}
              </span>
              <span class="text-xs text-n-slate-11 [overflow-wrap:anywhere]">
                {{ plainAddress(link.short_url) }}
              </span>
            </span>
            <Button
              type="button"
              variant="faded"
              color="slate"
              size="sm"
              class="shrink-0"
              :label="t('SHORT_LINKS.REPLY.EXISTING.INSERT')"
              :aria-label="
                t('SHORT_LINKS.REPLY.EXISTING.INSERT_LINK', {
                  url: plainAddress(link.short_url),
                })
              "
              data-testid="shorten-link-use"
              @click="use(link)"
            />
          </li>
        </ul>
        <p v-else-if="!isPending" class="mb-0 text-sm text-n-slate-11">
          {{ t('SHORT_LINKS.REPLY.EXISTING.EMPTY') }}
        </p>
      </section>
    </div>
    <!-- One button per line on phones: side by side the long label is cut. -->
    <template #footer>
      <div class="flex flex-col-reverse w-full gap-3 sm:flex-row">
        <Button
          type="button"
          variant="faded"
          color="slate"
          class="w-full"
          :label="t('SHORT_LINKS.REPLY.CANCEL')"
          data-testid="shorten-link-cancel"
          @click="close"
        />
        <Button
          type="submit"
          color="blue"
          class="w-full"
          :label="t('SHORT_LINKS.REPLY.SUBMIT')"
          :is-loading="isSaving"
          :disabled="isSaving"
          data-testid="shorten-link-submit"
        />
      </div>
    </template>
  </Dialog>
</template>
