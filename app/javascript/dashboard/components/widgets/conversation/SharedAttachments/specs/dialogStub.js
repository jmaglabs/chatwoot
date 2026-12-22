// The dialog of the app needs a real <dialog>; the modals only need its events.
export const dialogStub = close => ({
  name: 'Dialog',
  props: ['showConfirmButton', 'disableConfirmButton'],
  emits: ['confirm', 'close'],
  methods: { open: () => {}, close },
  template:
    '<div><slot /><button v-if="showConfirmButton" data-test-id="confirm" :disabled="disableConfirmButton" @click="$emit(\'confirm\')">send</button></div>',
});
