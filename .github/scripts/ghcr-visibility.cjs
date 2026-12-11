// Only the pre-created private package is allowed. Never create/fall back on 404.
module.exports = async function guard({github, context}) {
  const owner = context.repo.owner;
  const packageName = 'iterprep-api-private';
  let data;
  try {
    ({data} = await github.request('GET /users/{username}/packages/container/{package_name}', {
      username: owner,
      package_name: packageName,
    }));
  } catch {
    throw new Error('Cannot access the existing private GHCR package; publication is blocked.');
  }
  if (!data || data.name !== packageName || data.visibility !== 'private') {
    throw new Error('The existing iterprep-api-private package must be private; publication is blocked.');
  }
  if (data.repository && data.repository.full_name.toLowerCase() !== `${owner}/${context.repo.repo}`.toLowerCase()) {
    throw new Error('GHCR package is linked to a different repository.');
  }
  return {exists: true, visibility: 'private'};
};
