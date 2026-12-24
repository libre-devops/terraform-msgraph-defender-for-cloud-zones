# -------------------------------------------------------------------------------------------------
# Turn the zones into what Graph takes, and check them against what Graph accepts. The messages are
# written here, for the preconditions in main.tf and the warnings in checks.tf.
# -------------------------------------------------------------------------------------------------

locals {
  collection = "security/zones"

  # Every kind Graph lists but unknownFutureValue, which stands for a kind the caller's version of
  # the API cannot name.
  environment_kinds = [
    "awsAccount",
    "awsOrganization",
    "azureDevOpsOrganization",
    "azureSubscription",
    "devOpsConnection",
    "dockersHubOrganization",
    "gcpOrganization",
    "gcpProject",
    "gitHubOrganization",
    "gitLabGroup",
    "jFrogArtifactory",
  ]

  # Graph's limits.
  description_max_length  = 255
  display_name_max_length = 1024
  environments_max        = 1000
  zones_max               = 1000

  # The characters Graph takes in a zone's name, which is not documented. It took a space, a tab, a line break and a
  # no-break space, and no letter with an accent. Other kinds of space were not tried, and the plan lets them through.
  display_name_pattern = "^[0-9A-Za-z_\\s\\p{Z}-]*$"

  # A subscription's GUID, alone or as the path Graph takes. The schema has the same pattern.
  subscription_pattern = "^(/subscriptions/)?[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"

  # The kinds known by number, and what the number looks like.
  number_patterns = {
    awsAccount = "^[0-9]{12}$"
    gcpProject = "^[0-9]+$"
  }

  # The answers that must never be asked for again, as the provider tests retry_error_message_regex against them: the
  # ones that worked, of the calls that are given it, and the 404s for a zone and for an environment that is gone.
  # The last line has the names that are in a body, and the kinds. The other values are left out, because they may
  # not be known yet.
  answers_not_to_retry = <<-TEXT
    GET https://graph.microsoft.com/${var.api_version}/${local.collection}
    GET https://graph.microsoft.com/${var.api_version}/${local.collection}/05cfec937c214892a14448562ef4bf4a/environments
    DELETE https://graph.microsoft.com/${var.api_version}/${local.collection}/05cfec937c214892a14448562ef4bf4a/environments/02687862-a843-4846-81f0-efe9ef244daa
    RESPONSE 200: 200 OK
    RESPONSE 204: 204 No Content
    ERROR CODE UNAVAILABLE
    Response contained no body
    RESPONSE 404: 404 Not Found
    ERROR CODE: UnknownError
    { "error": { "code": "UnknownError", "message": "{\"title\":\"Error occurred.\",\"status\":404,\"detail\":\"CosmosBasedCloudScopesStoreDBClient.GetScopeAsync - 6db665e6-8294-47ee-ab0e-2036403cd730: CloudScope not found. TenantId: 6db665e6-8294-47ee-ab0e-2036403cd730, ScopeId: 05cfec937c214892a14448562ef4bf4a\"}", "innerError": { "date": "", "request-id": "", "client-request-id": "" } } }
    { "error": { "code": "UnknownError", "message": "{\"title\":\"Error occurred.\",\"status\":404,\"detail\":\"Environment '/subscriptions/02687862-a843-4846-81f0-efe9ef244daa' not found in scope '05cfec937c214892a14448562ef4bf4a'\"}", "innerError": { "date": "", "request-id": "", "client-request-id": "" } } }
    @odata.context @odata.nextLink @odata.type aggregations by count created dateTime description displayName id kind modified value ${join(" ", local.environment_kinds)}
  TEXT
}

# ---- gather -------------------------------------------------------------------------------------
locals {
  # A YAML key with nothing after it arrives as null. Such a zone is left out here, so that the guard
  # can name it: reading it further on would stop Terraform with an error that does not. Whether a zone
  # is null is no secret, but Terraform takes it for one when the zone holds a sensitive id, and refuses
  # a for_each over what follows from it.
  zones         = { for zone, z in var.zones : zone => z if nonsensitive(z != null) }
  display_names = { for zone, z in local.zones : zone => z.display_name == null ? zone : z.display_name }

  # The keys that cannot be a zone's name, so that no message says to use one as it is.
  keys_not_names = [for zone in keys(var.zones) : zone if trimspace(zone) == "" || !can(regex(local.display_name_pattern, zone))]

  # Every environment of every zone, one entry each. A kind or an id that is null, or not given at
  # all, is blank from here on, so that there is one case to check for.
  environments = flatten([
    for zone, z in local.zones : [
      for name, e in z.environments : {
        at   = "zone \"${zone}\", environment \"${name}\""
        key  = "${zone}/${name}"
        zone = zone
        name = name
        kind = try(e.kind, null) == null ? "" : e.kind
        id   = try(e.id, null) == null ? "" : e.id
      }
    ]
  ])

  # Keyed as in state, by zone and environment. An id is only ever a value here: one made in the same
  # run is not known at plan, and a key has to be. Grouped, so that two entries which make one key
  # ("a/b" with "c", and "a" with "b/c") are reported and neither silently wins.
  environments_by_key = { for e in local.environments : e.key => e... }

  # sent_id is what Graph takes, which for a subscription is a path. Its GUID goes in lower case, so
  # that a subscription written two ways is still one environment. address is where Graph finds it
  # again: a subscription by its bare GUID, because Graph would read the slashes of the path as part
  # of the address. urlencode() writes a space as +, which in a path means a plus sign.
  attachments = {
    for key, es in local.environments_by_key : key => merge(es[0], {
      sent_id = es[0].kind == "azureSubscription" ? "/subscriptions/${lower(trimprefix(es[0].id, "/subscriptions/"))}" : es[0].id
      address = es[0].kind == "azureSubscription" ? lower(trimprefix(es[0].id, "/subscriptions/")) : replace(urlencode(es[0].id), "+", "%20")
    })
  }

  # A list for every zone, an empty one included, so that nothing has to ask with try() whether there is one:
  # with one id in it that is not known yet, try() gives up on the whole list.
  attachments_by_zone = { for zone, z in local.zones : zone => [for name in keys(z.environments) : local.attachments["${zone}/${name}"]] }

  # What makes two entries one environment: the kind, and the id in any case. Zone by zone, so that an
  # id which is not known yet leaves no other zone undecided.
  attachments_by_id = {
    for zone, es in local.attachments_by_zone : zone => { for e in es : "${e.kind} ${lower(e.sent_id)}" => e... if trimspace(e.id) != "" }
  }

  # A name can be sensitive, and which keys share one is not.
  zones_by_name = nonsensitive({ for zone, name in local.display_names : lower(trimspace(name)) => zone... if trimspace(name) != "" })
}

# ---- check ---------------------------------------------------------------------------------------
locals {
  # Problems between entries, which their keys alone decide, so the plan always knows them all.
  violations = sort(concat(
    length(var.zones) <= local.zones_max ? [] : ["${length(var.zones)} zones are given. A tenant holds up to ${local.zones_max}"],
    [
      for zone, z in var.zones :
      "zone \"${zone}\": nothing is given. ${contains(local.keys_not_names, zone) ? "Give the zone a display_name" : "Write {} for a zone that needs no settings"}" if nonsensitive(z == null)
    ],
    [
      for key, es in local.environments_by_key :
      "${join(" and ", [for e in es : e.at])} would both be \"${key}\" in state. Take the slash out of one of the keys" if length(es) > 1
    ],
  ))

  # Problems of one zone, and below them of one environment: a message for each thing that can be
  # wrong, blank when it is right. Terraform hides a message made from a sensitive value. These hold
  # keys, field names and fixed text, and never the value, so nonsensitive() gives nothing away.
  zone_problems = {
    for zone, z in local.zones : zone => {
      display_name = nonsensitive(
        trimspace(local.display_names[zone]) == "" ? "zone \"${zone}\": display_name is blank. Give the zone a name${contains(local.keys_not_names, zone) ? "" : ", or leave display_name out to use the key"}." :
        length(local.display_names[zone]) > local.display_name_max_length ? "zone \"${zone}\": display_name is over ${local.display_name_max_length} characters. Shorten it." :
        can(regex(local.display_name_pattern, local.display_names[zone])) ? "" :
        "zone \"${zone}\": ${z.display_name == null ? "its key is its name too, and" : "display_name"} has a character that Graph refuses. ${z.display_name == null ? "Give the zone a display_name with" : "Use"} only A to Z, a to z, 0 to 9, spaces, hyphens and underscores."
      )
      description = nonsensitive(
        trimspace(z.description) == "" ? "zone \"${zone}\": description is blank, and Graph would keep the old one. Give some text, or leave description out." :
        length(z.description) > local.description_max_length ? "zone \"${zone}\": description is over ${local.description_max_length} characters. Shorten it." : ""
      )
      environments = (
        length(z.environments) > local.environments_max ? "zone \"${zone}\": ${length(z.environments)} environments are given. A zone holds up to ${local.environments_max}." :
        nonsensitive(join("\n", [
          for es in values(local.attachments_by_id[zone]) :
          "zone \"${zone}\": ${join(" and ", [for e in es : "\"${e.name}\""])} are the same environment. Keep one." if length(es) > 1
        ]))
      )
    }
  }

  environment_problems = {
    for key, e in local.attachments : key => {
      kind = nonsensitive(
        contains(local.environment_kinds, e.kind) ? "" : "${e.at}: kind is ${e.kind == "" ? "missing" : "not one Graph takes"}. Use one of ${join(", ", local.environment_kinds)}."
      )
      id = nonsensitive(
        trimspace(e.id) == "" ? "${e.at}: id is missing. Give ${e.kind == "azureSubscription" ? "the subscription's GUID" : "the id the environment has on its own platform"}." :
        e.kind == "azureSubscription" && !can(regex(local.subscription_pattern, e.id)) ? "${e.at}: id is not an Azure subscription's. Give its GUID, alone or as /subscriptions/<GUID>." : ""
      )
    }
  }
}

# ---- advise --------------------------------------------------------------------------------------
locals {
  # The keys of zones that share a name, a group for each name.
  shared_names = [for zones in values(local.zones_by_name) : join(" and ", zones) if length(zones) > 1]

  # An id that should be a number and is not is probably a name, or a number YAML read without quotes,
  # which has lost its leading zeros.
  not_numbers = nonsensitive([
    for key, e in local.attachments : key
    if contains(keys(local.number_patterns), e.kind) && trimspace(e.id) != "" && !can(regex(local.number_patterns[e.kind], e.id))
  ])

  # Graph decodes an encoded slash before it reads an address, so an id that holds one cannot be found
  # there. And the address holds the id without the kind, so two kinds with one id share it: a number can
  # be a project's and an organisation's. Neither happens to a subscription, which has a GUID of its own
  # to be found by. Leaving those out also keeps the answer known when a subscription's id is not.
  hard_to_detach = nonsensitive(concat(
    [for key, e in local.attachments : "${key}: its id holds a slash, which Graph does not take in an address even when it is encoded" if e.kind != "azureSubscription" && strcontains(e.id, "/")],
    flatten([
      for es in values(local.attachments_by_zone) : [
        for same in values({ for e in es : lower(e.id) => e... if e.kind != "azureSubscription" && trimspace(e.id) != "" }) :
        "${join(" and ", [for e in same : e.key])} have the same id, and the address of an environment does not give its kind" if length(distinct([for e in same : e.kind])) > 1
      ]
    ]),
  ))

  # Every zone in the tenant by its id, as the plan finds them and as the apply leaves them, the ids that
  # have each name, and which of these zones has which id. A zone without an id would end the comparison
  # without a word, so it is left out. One without a name is left out of the names, because reading it would stop
  # every plan, apply and destroy. Graph is not known to have either.
  tenant_zones = {
    plan  = try({ for z in data.msgraph_resource.zones_before[0].output.zones : z.id => z if z.id != null }, {})
    apply = try({ for z in data.msgraph_resource.zones_after[0].output.zones : z.id => z if z.id != null }, {})
  }
  tenant_names = { for phase, zones in local.tenant_zones : phase => { for id, z in zones : lower(trimspace(z.display_name)) => id... if z.display_name != null } }
  zones_by_id  = { for zone, r in msgraph_resource.zone : r.id => zone }

  # What Graph holds for each zone, keyed as attachments_by_id is so that each side is looked up in the
  # other. Searching a list for every environment instead adds seconds to each plan of a full zone. Left
  # out is a zone whose read gave no list, as with a mocked provider: that is not the same as a zone with
  # nothing in it. So is one whose name the tenant does not have. Nothing can be read of a zone before it
  # is made, and one like that would leave the first plan undecided. An environment without a kind or an id,
  # which Graph is not known to list, is left out for the same reason as a zone without a name.
  held_by_id = {
    for phase, names in local.tenant_names : phase => {
      for zone, read in data.msgraph_resource.environments : zone => { for h in read.output.environments : "${h.kind} ${lower(h.id)}" => h... if h.kind != null && h.id != null }
      if can(names[lower(trimspace(local.display_names[zone]))]) && try(read.output.environments, null) != null
    }
  }

  # Where the tenant differs from the configuration, written for whoever sees the warning: what is
  # wrong with each zone or environment, and what to do about it. The portal can put more in a zone than Graph has
  # kinds for, and zones refuses those. The comparisons here and above are made
  # with can(), which does not pass on that an id or a name is sensitive. contains() does, and Terraform
  # would then hide the whole warning.
  differences = {
    for phase, held in local.held_by_id : phase => sort(concat(
      [
        for key, e in local.attachments :
        "${key} is not attached. To attach it again: terraform apply -replace='module.<name>.msgraph_resource_action.attach[\"${key}\"]'"
        if can(held[e.zone]) && !can(held[e.zone]["${e.kind} ${lower(e.sent_id)}"])
      ],
      flatten([
        for zone, environments in held : [
          for id, hs in environments :
          "${zone}: ${hs[0].kind} ${hs[0].id} is attached and is not in the configuration. Detach it in the Defender portal${contains(local.environment_kinds, hs[0].kind) ? ", then add it to zones if it belongs there" : ". This module cannot attach one of its kind, so if it has to be in a zone, use one that Terraform does not manage"}"
          if !can(local.attachments_by_id[zone][id])
        ]
      ]),
      [
        for id, z in local.tenant_zones[phase] :
        "${join(", ", local.zones_by_name[lower(trimspace(z.display_name))])}: another zone in the tenant has this name, with the id ${id}. If it is the one to manage, import it as the README shows. If not, give this one another display_name, or rename or delete the other in the Defender portal"
        if can(local.zones_by_name[lower(trimspace(z.display_name))]) && !can(local.zones_by_id[id])
      ],
    ))
  }
}
