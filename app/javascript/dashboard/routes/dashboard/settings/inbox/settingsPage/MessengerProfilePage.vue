<script setup>
import { onMounted, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import InboxesAPI from 'dashboard/api/inboxes';
import Input from 'dashboard/components-next/input/Input.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import FacebookReauthorize from '../facebook/Reauthorize.vue';

// What people see on Messenger before and beside the chat with the page:
// introduction, ready questions and the fixed menu. Nothing changes on the
// page until the administrator saves.
const props = defineProps({
  inbox: { type: Object, required: true },
});
const emit = defineEmits(['openWhoAnswers']);

// The same limits as Facebook::MessengerProfile.
const LIMITS = {
  greeting: 160,
  questions: 4,
  question: 80,
  menu: 5,
  title: 30,
};

const { t } = useI18n();

const isLoading = ref(true);
const loadFailed = ref(false);
const isSaving = ref(false);
const saveError = ref('');
const needsReconnect = ref(false);
const form = reactive({
  enabled: false,
  greeting: '',
  questions: [],
  menu: [],
});

const show = profile => {
  form.enabled = profile.enabled;
  form.greeting = profile.greeting;
  form.questions = [...profile.questions];
  form.menu = profile.menu.map(({ title, url }) => ({ title, url: url || '' }));
};

const load = async () => {
  isLoading.value = true;
  loadFailed.value = false;
  try {
    const { data } = await InboxesAPI.getMessengerProfile(props.inbox.id);
    show(data.payload);
  } catch (error) {
    loadFailed.value = true;
  } finally {
    isLoading.value = false;
  }
};

const save = async () => {
  if (isSaving.value) return;
  isSaving.value = true;
  saveError.value = '';
  needsReconnect.value = false;
  try {
    const { data } = await InboxesAPI.updateMessengerProfile(props.inbox.id, {
      ...form,
    });
    show(data.payload);
    useAlert(
      form.enabled
        ? t('MESSENGER_PROFILE.SAVED_ON')
        : t('MESSENGER_PROFILE.SAVED')
    );
  } catch (error) {
    saveError.value =
      error?.response?.data?.message || t('MESSENGER_PROFILE.SAVE_ERROR');
    needsReconnect.value = error?.response?.data?.reconnect === true;
  } finally {
    isSaving.value = false;
  }
};

onMounted(load);
</script>

<template>
  <div class="flex flex-col gap-4 pb-10">
    <div v-if="isLoading" class="flex py-4">
      <Spinner />
    </div>
    <div
      v-else-if="loadFailed"
      role="alert"
      class="flex flex-wrap items-center justify-between gap-3 px-4 py-3 rounded-xl bg-n-ruby-3 text-n-ruby-11 text-body-main"
    >
      <span>{{ t('MESSENGER_PROFILE.LOAD_ERROR') }}</span>
      <NextButton
        :label="t('MESSENGER_PROFILE.RETRY')"
        slate
        faded
        sm
        @click="load"
      />
    </div>
    <form
      v-else
      class="flex flex-col gap-4"
      data-testid="messenger-profile"
      @submit.prevent="save"
    >
      <section
        class="flex items-start justify-between gap-4 px-4 py-3 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
      >
        <div class="flex flex-col gap-1">
          <span class="text-heading-3 text-n-slate-12">
            {{ t('MESSENGER_PROFILE.ENABLED.LABEL') }}
          </span>
          <span class="text-body-main text-n-slate-11">
            {{ t('MESSENGER_PROFILE.ENABLED.HELP') }}
          </span>
        </div>
        <Switch
          v-model="form.enabled"
          data-testid="messenger-profile-enabled"
          :aria-label="t('MESSENGER_PROFILE.ENABLED.LABEL')"
        />
      </section>

      <section
        class="flex flex-col gap-3 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
      >
        <div class="flex flex-col gap-1">
          <h3 class="mb-0 text-heading-3 text-n-slate-12">
            {{ t('MESSENGER_PROFILE.GREETING.TITLE') }}
          </h3>
          <p class="mb-0 text-body-main text-n-slate-11">
            {{ t('MESSENGER_PROFILE.GREETING.HELP') }}
          </p>
        </div>
        <TextArea
          id="messenger-profile-greeting"
          v-model="form.greeting"
          :label="t('MESSENGER_PROFILE.GREETING.LABEL')"
          :placeholder="t('MESSENGER_PROFILE.GREETING.PLACEHOLDER')"
          :max-length="LIMITS.greeting"
          show-character-count
          auto-height
        />
      </section>

      <section
        class="flex flex-col gap-3 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
      >
        <div class="flex flex-col gap-1">
          <h3 class="mb-0 text-heading-3 text-n-slate-12">
            {{ t('MESSENGER_PROFILE.QUESTIONS.TITLE') }}
          </h3>
          <p class="mb-0 text-body-main text-n-slate-11">
            {{ t('MESSENGER_PROFILE.QUESTIONS.HELP') }}
          </p>
        </div>
        <div
          v-for="(_, index) in form.questions"
          :key="index"
          class="flex items-end gap-2"
          data-testid="messenger-question"
        >
          <div class="flex-1 min-w-0">
            <Input
              v-model="form.questions[index]"
              :label="
                t('MESSENGER_PROFILE.QUESTIONS.LABEL', { number: index + 1 })
              "
              :placeholder="t('MESSENGER_PROFILE.QUESTIONS.PLACEHOLDER')"
              :maxlength="LIMITS.question"
            />
          </div>
          <NextButton
            type="button"
            icon="i-lucide-trash-2"
            slate
            ghost
            class="shrink-0"
            :aria-label="
              t('MESSENGER_PROFILE.QUESTIONS.REMOVE', { number: index + 1 })
            "
            @click="form.questions.splice(index, 1)"
          />
        </div>
        <NextButton
          v-if="form.questions.length < LIMITS.questions"
          type="button"
          icon="i-lucide-plus"
          sm
          slate
          faded
          class="self-start"
          data-testid="messenger-add-question"
          :label="t('MESSENGER_PROFILE.QUESTIONS.ADD')"
          @click="form.questions.push('')"
        />
      </section>

      <section
        class="flex flex-col gap-3 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
      >
        <div class="flex flex-col gap-1">
          <h3 class="mb-0 text-heading-3 text-n-slate-12">
            {{ t('MESSENGER_PROFILE.MENU.TITLE') }}
          </h3>
          <p class="mb-0 text-body-main text-n-slate-11">
            {{ t('MESSENGER_PROFILE.MENU.HELP') }}
          </p>
        </div>
        <div
          v-for="(item, index) in form.menu"
          :key="index"
          class="flex flex-col gap-2 p-3 border rounded-xl border-n-weak sm:flex-row sm:items-end"
          data-testid="messenger-menu-item"
        >
          <Input
            v-model="item.title"
            class="sm:w-56"
            :label="t('MESSENGER_PROFILE.MENU.NAME')"
            :placeholder="t('MESSENGER_PROFILE.MENU.NAME_PLACEHOLDER')"
            :maxlength="LIMITS.title"
          />
          <div class="flex-1 min-w-0">
            <Input
              v-model="item.url"
              type="url"
              :label="t('MESSENGER_PROFILE.MENU.LINK')"
              :placeholder="t('MESSENGER_PROFILE.MENU.LINK_PLACEHOLDER')"
            />
          </div>
          <NextButton
            type="button"
            icon="i-lucide-trash-2"
            slate
            ghost
            class="self-end shrink-0"
            :aria-label="
              t('MESSENGER_PROFILE.MENU.REMOVE', { number: index + 1 })
            "
            @click="form.menu.splice(index, 1)"
          />
        </div>
        <NextButton
          v-if="form.menu.length < LIMITS.menu"
          type="button"
          icon="i-lucide-plus"
          sm
          slate
          faded
          class="self-start"
          data-testid="messenger-add-menu"
          :label="t('MESSENGER_PROFILE.MENU.ADD')"
          @click="form.menu.push({ title: '', url: '' })"
        />
      </section>

      <section
        class="flex flex-col gap-1 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
      >
        <h3 class="mb-0 text-heading-3 text-n-slate-12">
          {{ t('MESSENGER_PROFILE.ANSWERS.TITLE') }}
        </h3>
        <p class="mb-0 text-body-main text-n-slate-11">
          {{ t('MESSENGER_PROFILE.ANSWERS.HELP') }}
        </p>
        <button
          type="button"
          class="self-start p-0 text-sm font-medium underline text-n-slate-12"
          data-testid="messenger-who-answers"
          @click="emit('openWhoAnswers')"
        >
          {{ t('MESSENGER_PROFILE.ANSWERS.LINK') }}
        </button>
      </section>

      <FacebookReauthorize
        v-if="needsReconnect && !inbox.reauthorization_required"
        :inbox="inbox"
        :description="saveError"
        role="alert"
        data-testid="messenger-profile-error"
        class="flex-wrap !mx-0"
      />
      <p
        v-else-if="saveError"
        role="alert"
        data-testid="messenger-profile-error"
        class="px-4 py-3 mb-0 rounded-xl bg-n-ruby-3 text-n-ruby-11 text-body-main"
      >
        {{ saveError }}
      </p>
      <NextButton
        type="submit"
        class="self-start"
        data-testid="messenger-profile-save"
        :label="t('MESSENGER_PROFILE.SAVE')"
        :is-loading="isSaving"
        :disabled="isSaving"
      />
    </form>
  </div>
</template>
