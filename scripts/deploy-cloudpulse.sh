#!/usr/bin/env bash
set -euo pipefail

: "${RESOURCE_GROUP:?Set the RESOURCE_GROUP repository variable}"
: "${WEB_URL:?Set the WEB_URL repository variable}"
: "${REGISTRY:?Expected the registry from the publish job}"
: "${API_DIGEST:?Expected the API digest from the publish job}"
: "${WEB_DIGEST:?Expected the frontend digest from the publish job}"
: "${WORKER_DIGEST:?Expected the worker digest from the publish job}"

web_url="${WEB_URL%/}"
frontend_host=$(az containerapp show --resource-group "$RESOURCE_GROUP" --name cloudpulse-web \
  --query properties.configuration.ingress.fqdn --output tsv --only-show-errors)
if [[ -z "$frontend_host" || "$web_url" != "https://$frontend_host" ]]; then
  echo "::error::WEB_URL must be the HTTPS ingress of cloudpulse-web."
  exit 1
fi

deploy_app() {
  local component="$1" app="$2" image="$3"
  local attempt state revision
  az containerapp update --resource-group "$RESOURCE_GROUP" --name "$app" \
    --container-name "$app" --image "$image" --output none --only-show-errors

  for attempt in {1..24}; do
    state=$(az containerapp show --resource-group "$RESOURCE_GROUP" --name "$app" \
      --query '{latest:properties.latestRevisionName,ready:properties.latestReadyRevisionName,containers:properties.template.containers[].{name:name,image:image}}' \
      --output json --only-show-errors)
    if revision=$(jq -er --arg name "$app" --arg image "$image" '
      select(.latest != null and .latest == .ready)
      | select(any(.containers[]; .name == $name and .image == $image))
      | .ready
    ' <<< "$state"); then
      printf 'DEPLOY_RESULT component=%s target=%s image=%s\n' "$component" "$revision" "$image"
      printf '| `%s` | `%s` | `%s` |\n' "$app" "$revision" "$image" >> "$GITHUB_STEP_SUMMARY"
      return 0
    fi
    sleep 5
  done
  echo "::error::$app did not report a ready revision with the published image."
  return 1
}

verify_site() {
  local attempt page health ready summary latest_check
  local curl_options=(--fail --silent --show-error --connect-timeout 5 --max-time 15)
  for attempt in {1..18}; do
    if page=$(curl "${curl_options[@]}" "$web_url/") &&
      [[ "$page" == *"<title>CloudPulse"* ]] &&
      health=$(curl "${curl_options[@]}" "$web_url/api/health") &&
      jq -e --arg sha "$GITHUB_SHA" '.status == "ok" and .version == $sha' <<< "$health" >/dev/null &&
      ready=$(curl "${curl_options[@]}" "$web_url/api/ready") &&
      jq -e '.status == "ready"' <<< "$ready" >/dev/null &&
      summary=$(curl "${curl_options[@]}" "$web_url/api/summary") &&
      jq -e '.history | type == "array"' <<< "$summary" >/dev/null; then
      latest_check=$(jq -er '(.latest.id // 0) | numbers' <<< "$summary")
      printf 'SMOKE_RESULT frontend=success api_health=success api_ready=success api_version=%s latest_check=%s\n' "$GITHUB_SHA" "$latest_check"
      printf '\nFrontend, API version, PostgreSQL readiness and monitoring history passed.\n' >> "$GITHUB_STEP_SUMMARY"
      return 0
    fi
    sleep 10
  done
  echo "::error::The frontend, exact API version or PostgreSQL smoke checks did not pass."
  return 1
}

{
  printf '## Azure Container Apps deployment\n\n'
  printf 'ACR commit tag `%s`\n\n' "$GITHUB_SHA"
  printf '| Resource | Ready revision or job | Deployed image |\n'
  printf '| --- | --- | --- |\n'
} >> "$GITHUB_STEP_SUMMARY"

deploy_app api cloudpulse-api "$REGISTRY/cloudpulse-api@$API_DIGEST"
deploy_app web cloudpulse-web "$REGISTRY/cloudpulse-web@$WEB_DIGEST"

worker_image="$REGISTRY/cloudpulse-worker@$WORKER_DIGEST"
az containerapp job update --resource-group "$RESOURCE_GROUP" --name monitor-worker \
  --container-name monitor-worker --image "$worker_image" --output none --only-show-errors
configured_image=$(az containerapp job show --resource-group "$RESOURCE_GROUP" --name monitor-worker \
  --query "properties.template.containers[?name=='monitor-worker'].image | [0]" --output tsv --only-show-errors)
if [[ "$configured_image" != "$worker_image" ]]; then
  echo "::error::monitor-worker did not report the published image."
  exit 1
fi
printf 'DEPLOY_RESULT component=worker target=monitor-worker image=%s\n' "$worker_image"
printf '| `monitor-worker` | `monitor-worker` | `%s` |\n' "$worker_image" >> "$GITHUB_STEP_SUMMARY"

verify_site
