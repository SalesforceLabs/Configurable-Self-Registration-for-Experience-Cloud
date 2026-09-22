/*****************************************************************************************************
 * AUTHOR         : Jamie Lowe (Salesforce)
 * CREATE DATE    : 07/09/2026
 * PURPOSE        : Receives the result of Custom Metadata deployments queued by CmdtConfigurationController.
 *****************************************************************************************************/
public class CmdtMetadataDeployCallback implements Metadata.DeployCallback {

    private static final Integer ERROR_MESSAGE_MAX_LENGTH = 32768;

    @TestVisible
    static Experience_Cloud_CMDT_Deploy__e lastPublishedEvent;

    /**
     * @description Logs the outcome of an asynchronous Custom Metadata deployment and publishes a
     * Platform Event so the cmdtConfigurationAdmin LWC can reload the configuration once the
     * deployment has actually been applied, rather than guessing with a fixed delay.
     */
    public void handleResult(Metadata.DeployResult result, Metadata.DeployCallbackContext context) {
        if (result == null) {
            return;
        }

        if (result.status == Metadata.DeployStatus.Succeeded) {
            System.debug(LoggingLevel.INFO, 'Experience Cloud CMDT deployment succeeded. Job Id: ' + result.id);
            publishDeploymentEvent(result, null);
            return;
        }

        List<String> errors = new List<String>();
        errors.add('Experience Cloud CMDT deployment did not succeed. Status: ' + result.status + '. Job Id: ' + result.id);

        if (String.isNotBlank(result.errorMessage)) {
            errors.add(result.errorMessage);
        }

        if (result.details != null && result.details.componentFailures != null) {
            for (Metadata.DeployMessage failure : result.details.componentFailures) {
                errors.add(failure.fullName + ': ' + failure.problem);
            }
        }

        String errorMessage = String.join(errors, '\n');
        System.debug(LoggingLevel.ERROR, errorMessage);
        publishDeploymentEvent(result, errorMessage);
    }

    private static void publishDeploymentEvent(Metadata.DeployResult result, String errorMessage) {
        Experience_Cloud_CMDT_Deploy__e deployEvent = new Experience_Cloud_CMDT_Deploy__e();
        deployEvent.Job_Id__c = String.valueOf(result.id);
        deployEvent.Status__c = String.valueOf(result.status);
        deployEvent.Error_Message__c = truncate(errorMessage);

        lastPublishedEvent = deployEvent;
        EventBus.publish(deployEvent);
    }

    private static String truncate(String errorMessage) {
        if (String.isBlank(errorMessage)) {
            return null;
        }
        return errorMessage.length() > ERROR_MESSAGE_MAX_LENGTH
            ? errorMessage.substring(0, ERROR_MESSAGE_MAX_LENGTH)
            : errorMessage;
    }
}