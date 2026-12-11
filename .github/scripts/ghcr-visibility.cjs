// GHCR is private on first publication, independently of repository visibility.
// Fail closed on API errors or any existing non-private/foreign package.
module.exports = async function guard({github, context, allowMissing}) {
  const owner = context.repo.owner;
  let data;
  try {
    ({data} = await github.request('GET /users/{username}/packages/container/{package_name}', {
      username: owner,
      package_name: 'iterprep-api',
    }));
  } catch (error) {
    if (error.status === 404 && allowMissing) {
      return {exists: false};
    }
    throw new Error('Cannot verify private GHCR package; publication is blocked.');
  }
  if (data.visibility !== 'private') {
    throw new Error('GHCR package must remain private; publication is blocked.');
  }
  if (data.repository && data.repository.full_name.toLowerCase() !== `${owner}/${context.repo.repo}`.toLowerCase()) {
    throw new Error('GHCR package is linked to a different repository.');
  }
  return {exists: true, visibility: 'private'};
};
