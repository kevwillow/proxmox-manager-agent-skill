# Remove a guest for good

product: pve

Show each plan, wait for a yes. Tasks need task.succeeded=true. Failed read, failed write, timeout: stop. Paths say qemu; a container uses lxc.

1. The operator names {node} and {vmid}. GET /nodes/{node}/qemu/{vmid}/pending with fields=key. GET /nodes/{node}/qemu/{vmid}/config with fields=name (hostname for lxc), digest, and each of protection, lock, template only if the key list has it. The operator confirms the name; it and digest are its identity. Stop if protection is 1, lock is set, or template is 1.
2. GET /nodes/{node}/storage with content=backup (fields=storage,active); inactive: unread. For each active {storage}: GET /nodes/{node}/storage/{storage}/content with content=backup and the vmid (fields=volid,ctime). Proxmox hides backups unless GET /access/permissions lists VM.Backup with path=/vms/{vmid} and Datastore.AllocateSpace with path=/storage/{storage}: else an empty list is unread. Report the newest (listed, not tested). None or any unread: go on only on a yes.
3. GET /nodes/{node}/qemu/{vmid}/snapshot (fields=name): these go with it. GET /cluster/ha/resources, GET /cluster/backup, GET /cluster/replication: report entries naming it; purge removes them. Jobs by all or pool remain.
4. GET /nodes/{node}/qemu/{vmid}/status/current (fields=status). Running: re-read step 1's fields, stop unless unchanged, POST /nodes/{node}/qemu/{vmid}/status/shutdown with timeout=120. Failed or still running: stop; a forced stop is the operator's call.
5. On a separate yes: re-read step 1's fields; stop unless unchanged. DELETE /nodes/{node}/qemu/{vmid} with purge=1. GET /cluster/resources with type=vm (fields=vmid): it must be gone.

Report name, newest backup (untested), what went with it, gone? All backups and unreferenced disks stay.
