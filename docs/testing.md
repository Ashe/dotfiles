# Testing

Test a change by evaluating every configuration it reaches and building every x86_64-linux one it reaches. A change isn't ready to hand back until this passes. A change that reaches no configuration, such as one to docs, needs no build.

## What a change reaches

- Every configuration imports every module of its kind, so a module change means evaluating all NixOS or all home configurations and building the ones that enable it.
- A host file reaches only that host. A `lib` change reaches everything.
- No configuration uses `packages`, so a package change is tested by building it directly.

## Commands

- Eval a host: `nix eval .#nixosConfigurations.<host>.config.system.build.toplevel.drvPath`
- Eval a home: `nix eval '.#homeConfigurations."<name>".activationPackage.drvPath'`
- Build a host: `nh os build . -H <host>`
- Build a home: `nh home build . -c <name>`
- Build a package: `nix build .#<pkg> --no-link`

`artemis` is aarch64-darwin, so eval it but don't build it. nh's package diff compares against this machine, so it only means something for `tomoe` and `ashe@tomoe`. Run only one system or home build at a time to keep memory free, even across workspaces.

Warnings that were already there aren't failures, so compare the output before and after the change.
