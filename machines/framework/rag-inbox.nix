{pkgs, ...}: let
  # Converts /mnt/rag/inbox drops with docling-serve on markv's GPU and writes the results
  # back to nas over NFS (see rag-inbox-watch.sh). Replaces the old cron job on nas, whose
  # CPU-only Docling froze the box.
  watch = pkgs.writeShellApplication {
    name = "rag-inbox-watch";
    runtimeInputs = with pkgs; [bash coreutils curl docker findutils jq openssh systemd util-linux];
    # The script handles its own errors per file; errexit would abort a whole batch.
    bashOptions = ["nounset"];
    text = builtins.readFile ./rag-inbox-watch.sh;
  };
in {
  environment.systemPackages = [watch];

  systemd.user = {
    services.rag-inbox-watch = {
      description = "Convert RAG inbox drops with Docling on markv";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${watch}/bin/rag-inbox-watch";
        TimeoutStartSec = "6h"; # big manuals; the script has its own per-file limit
        Nice = 10;
      };
    };
    timers.rag-inbox-watch = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnBootSec = "3min";
        OnUnitInactiveSec = "2min";
      };
    };
  };
}
