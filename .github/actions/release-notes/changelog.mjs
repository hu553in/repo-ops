export default {
  commits: {
    merges: undefined,
  },
  writer: {
    // Skip the empty unreleased flush even when no root package.json matches the tag.
    doFlush: false,
  },
};
