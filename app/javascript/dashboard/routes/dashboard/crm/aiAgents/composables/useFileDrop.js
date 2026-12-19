import { onBeforeUnmount, onMounted, ref } from 'vue';

// Files dropped anywhere on the page. Dragged text is left to the browser, so
// it can still be moved into a field; useDropZone cannot tell it from a .txt.
export const useFileDrop = onDrop => {
  const isOver = ref(false);
  let depth = 0;

  const setDepth = value => {
    depth = Math.max(value, 0);
    isOver.value = depth > 0;
  };

  const ACTIONS = {
    dragenter: () => setDepth(depth + 1),
    dragleave: () => setDepth(depth - 1),
    dragover: event => {
      event.dataTransfer.dropEffect = 'copy';
    },
    drop: event => {
      setDepth(0);
      onDrop([...event.dataTransfer.files]);
    },
  };

  const handle = event => {
    if (!event.dataTransfer?.types.includes('Files')) return;
    event.preventDefault();
    ACTIONS[event.type](event);
  };

  onMounted(() =>
    Object.keys(ACTIONS).forEach(name =>
      document.addEventListener(name, handle)
    )
  );
  onBeforeUnmount(() =>
    Object.keys(ACTIONS).forEach(name =>
      document.removeEventListener(name, handle)
    )
  );

  return { isOver };
};
