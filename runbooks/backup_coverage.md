# Check which guests have no recent backup

product: pve

Reads only: never write. Read with the fields named. An empty list is an answer, except in step 4; one that fails or is refused is unread.

1. GET /cluster/backup-info/not-backed-up (fields=vmid). Unread: stop. These guests are selected by no backup job (whether jobs are enabled is not checked). Drop templates the operator does not count.
2. GET /cluster/resources with type=vm (fields=vmid,template). Unread: stop. Templates count only if the operator says so.
3. GET /nodes (fields=node,status). Unread: stop. Each offline node is unread. For each online {node}: GET /nodes/{node}/storage with content=backup (fields=storage,active); each inactive one is unread.
4. For each active {storage}: GET /nodes/{node}/storage/{storage}/content with content=backup (fields=vmid,ctime). Proxmox leaves out, with no error, the backups this token may not see, so GET /access/permissions with path=/storage/{storage}: Datastore.Allocate sees them all. Else it needs Datastore.AllocateSpace there and VM.Backup on the guest. Neither Datastore one: that storage is unread. In steps 4 and 5 a right counts if listed, even as 0.
5. For each guest from step 2, take its newest ctime across all storages. None, or older than the operator's limit (7 days if none given): flag it, with its age. While any node or storage is unread, none or too old is unknown. So is a guest whose GET /access/permissions with path=/vms/{vmid} lacks VM.Backup, unless Datastore.Allocate is on every storage.

Report three lists: guests in no job (step 1), guests flagged in step 5, nodes or storages unread, with the guests left unknown. Say "every guest has a recent backup and a job" only when all three are empty, every read answered and no guest is unknown.
