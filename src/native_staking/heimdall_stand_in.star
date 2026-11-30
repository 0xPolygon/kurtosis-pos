constants = import_module("../config/constants.star")

SERVICE_NAME = "l2-cl-native-staking-stand-in"
STATIC_FILES_PATH = "../../static_files/native_staking"
MOUNT_PATH = "/opt/native-staking"
FIRST_PORT_NUMBER = 1317


def launch(plan, cl_api_urls):
    """Launch the stand-in for Heimdall's native staking queries.

    Returns one URL per entry of cl_api_urls, in the same order. Each forwards to
    that Heimdall, except for the two record queries, which the stand-in answers.
    """
    files_artifact = plan.upload_files(
        name="l2-cl-native-staking-stand-in-files",
        src=STATIC_FILES_PATH,
    )

    ports = {}
    upstreams = []
    for index, cl_api_url in enumerate(cl_api_urls):
        port_number = FIRST_PORT_NUMBER + index
        ports[_port_id(index)] = PortSpec(
            number=port_number,
            application_protocol="http",
        )
        upstreams.append("{}={}".format(port_number, cl_api_url))

    service = plan.add_service(
        name=SERVICE_NAME,
        config=ServiceConfig(
            image=constants.IMAGES.get("native_staking_stand_in_image"),
            ports=ports,
            files={MOUNT_PATH: files_artifact},
            env_vars={
                "UPSTREAMS": ",".join(upstreams),
                "RECORDS_FILE": "{}/records.json".format(MOUNT_PATH),
            },
            entrypoint=["python3", "{}/heimdall_stand_in.py".format(MOUNT_PATH)],
        ),
    )
    return [service.ports[_port_id(index)].url for index in range(len(cl_api_urls))]


def _port_id(index):
    return "http-{}".format(index + 1)
