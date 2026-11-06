"""Checkout verification v2.1. Observe bytes; never rewrite input files."""

import hashlib
import json
from pathlib import PurePosixPath
import re


# Trust root for contract v2.1: reviewed baseline LF document, not caller data.
# Covers all original paths/pins/reviews. Kinds are fixed by the suffix rule below.
# A future baseline requires a separately reviewed/versioned verifier change.
TRUSTED_BASELINE_LF_BYTES = 38987
TRUSTED_BASELINE_LF_SHA256 = "380d08283ff78180477c2b2d98eba3d616a40dcca2d35422830f0e1e891ed1cd"


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def document(data):
    def unique(pairs):
        result = {}
        for key, value in pairs:
            if key in result:
                raise ValueError("json.duplicate_key:" + key)
            result[key] = value
        return result

    return json.loads(data.decode("utf-8"), object_pairs_hook=unique,
                      parse_constant=lambda x: (_ for _ in ()).throw(ValueError(x)))


def lf_bytes(data):
    """Only uniform LF or uniform CRLF; no BOM, bare CR or mixed EOL."""
    if data.startswith((b"\xef\xbb\xbf", b"\xff\xfe", b"\xfe\xff")):
        raise ValueError("baseline.bom")
    without_pairs = data.replace(b"\r\n", b"")
    if b"\r" in without_pairs:
        raise ValueError("baseline.bare_cr")
    if b"\r\n" in data and b"\n" in without_pairs:
        raise ValueError("baseline.mixed_eol")
    return data.replace(b"\r\n", b"\n"), "CRLF" if b"\r\n" in data else "LF"


def _pin(size, digest):
    if type(size) is not int or size < 0 or not isinstance(digest, str) or not re.fullmatch(r"[0-9a-f]{64}", digest):
        raise ValueError("baseline.pin_invalid")


def _path(value):
    if not isinstance(value, str) or not value or "\\" in value or ":" in value:
        raise ValueError("baseline.path_invalid")
    path = PurePosixPath(value)
    if not path.parts or path.is_absolute() or ".." in path.parts or path.as_posix() != value:
        raise ValueError("baseline.path_invalid")
    return path


def verify(baseline_data, contract_data, root):
    """Return raw observations for every declared file, including rejections.

    The reviewed sidecar binds the exact LF baseline document and closed path
    set. Existing reference pins are not regenerated or treated as suggestions.
    """
    contract = document(contract_data)
    if not isinstance(contract, dict) or set(contract) != {"format", "baseline_lf_bytes", "baseline_lf_sha256", "files"} or contract["format"] != "noura.checkout_verification.v2.1":
        raise ValueError("baseline.contract_invalid")
    _pin(contract["baseline_lf_bytes"], contract["baseline_lf_sha256"])
    reference, _ = lf_bytes(baseline_data)
    if len(reference) != contract["baseline_lf_bytes"] or sha256(reference) != contract["baseline_lf_sha256"]:
        raise ValueError("baseline.reference_mismatch")
    if (len(reference), sha256(reference)) != (TRUSTED_BASELINE_LF_BYTES,
                                              TRUSTED_BASELINE_LF_SHA256):
        raise ValueError("baseline.trust_anchor_mismatch:original_v2.1_reference_required")
    baseline = document(reference)
    if not isinstance(baseline, dict) or baseline.get("format") != "noura.food_dataset_baseline.v2" or not isinstance(baseline.get("files"), list) or not isinstance(contract["files"], list):
        raise ValueError("baseline.declaration_invalid")
    declarations = {}
    for entry in contract["files"]:
        if not isinstance(entry, dict) or set(entry) != {"path", "kind"}:
            raise ValueError("baseline.declaration_invalid")
        path = _path(entry["path"])
        kind = entry["kind"]
        if not isinstance(kind, str) or kind not in {"utf8_json_lf_or_crlf", "binary_exact"} or (path.suffix == ".json") != (kind == "utf8_json_lf_or_crlf") or str(path) in declarations:
            raise ValueError("baseline.declaration_invalid")
        declarations[str(path)] = kind
    pins = {}
    for item in baseline["files"]:
        if not isinstance(item, dict) or set(item) != {"path", "bytes", "sha256", "git_blob_bytes", "git_blob_sha256"}:
            raise ValueError("baseline.pin_invalid")
        path = str(_path(item["path"]))
        if path in pins:
            raise ValueError("baseline.path_duplicate")
        _pin(item["bytes"], item["sha256"])
        _pin(item["git_blob_bytes"], item["git_blob_sha256"])
        pins[path] = item
    if not pins or pins.keys() != declarations.keys():
        raise ValueError("baseline.path_set_mismatch")
    if root.is_symlink() or not root.is_dir():
        raise ValueError("baseline.root_invalid")
    observations = []
    for name, item in pins.items():
        observation = {"path": name, "kind": declarations[name], "raw_bytes": None,
                       "raw_sha256": None, "representation": "unavailable", "accepted": False}
        observations.append(observation)
        try:
            path = root
            for part in PurePosixPath(name).parts:
                path = path / part
                if path.is_symlink():
                    raise ValueError("baseline.symlink")
            if not path.is_file() or path.stat().st_nlink != 1:
                raise ValueError("baseline.not_regular_single_file")
            data = path.read_bytes()
            observation.update(raw_bytes=len(data), raw_sha256=sha256(data), representation="binary")
            if declarations[name] == "binary_exact":
                if (item["git_blob_bytes"], item["git_blob_sha256"]) != (item["bytes"], item["sha256"]):
                    raise ValueError("baseline.binary_pin_conflict")
                if len(data) != item["bytes"] or sha256(data) != item["sha256"]:
                    raise ValueError("baseline.binary_changed")
            else:
                observation["representation"] = "rejected_text"
                lf, representation = lf_bytes(data)
                observation["representation"] = representation
                document(lf)  # Eligibility check only; NEVER compare JSON semantics.
                if len(lf) != item["git_blob_bytes"] or sha256(lf) != item["git_blob_sha256"]:
                    raise ValueError("baseline.lf_pin_mismatch")
                crlf = lf.replace(b"\n", b"\r\n")
                if (item["bytes"], item["sha256"]) not in {(len(lf), sha256(lf)), (len(crlf), sha256(crlf))}:
                    raise ValueError("baseline.reference_pin_conflict")
                # Equality is redundant with strict EOL parsing but documents
                # the complete, exact two-member byte set being authorized.
                if data not in (lf, crlf):
                    raise ValueError("baseline.representation_invalid")
            observation["accepted"] = True
        except (ValueError, OSError) as error:
            observation["error"] = str(error) if isinstance(error, ValueError) else "baseline.file_unavailable"
    return observations
